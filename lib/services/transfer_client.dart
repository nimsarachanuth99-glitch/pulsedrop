import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:uuid/uuid.dart';

import '../models/models.dart';

class TransferClient {
  final _uuid = const Uuid();
  final Set<String> _cancelledSessions = {};

  void cancelSession(String sessionId) {
    _cancelledSessions.add(sessionId);
  }

  Future<bool> sendText({
    required DeviceInfo self,
    required DeviceInfo target,
    required String text,
    String? pin,
  }) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    try {
      final req = await client.postUrl(Uri.parse('${target.baseUrl}/api/clipboard'));
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode({
        'sender': self.toJson(),
        'text': text,
        if (pin != null && pin.isNotEmpty) 'pin': pin,
      }));
      final resp = await req.close().timeout(const Duration(seconds: 10));
      final body = await resp.transform(utf8.decoder).join();
      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        return true;
      }
      final err = _extractError(body);
      throw Exception(err ?? 'Server returned ${resp.statusCode}');
    } finally {
      client.close(force: true);
    }
  }

  Future<void> sendFiles({
    required DeviceInfo self,
    required DeviceInfo target,
    required List<StagedFile> files,
    String? pin,
    required void Function(ActiveTransfer transfer) onProgress,
    required void Function(HistoryEntry entry) onHistory,
  }) async {
    if (files.isEmpty) return;

    final requestClient = HttpClient()
      ..connectionTimeout = const Duration(seconds: 8);
    String sessionId;
    String token;

    try {
      final req = await requestClient
          .postUrl(Uri.parse('${target.baseUrl}/api/transfer/request'));
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode({
        'sender': self.toJson(),
        'files': files.map((f) => f.toOfferJson()).toList(),
        if (pin != null && pin.isNotEmpty) 'pin': pin,
      }));
      final resp = await req.close().timeout(const Duration(minutes: 2));
      final body = await resp.transform(utf8.decoder).join();
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        final err = _extractError(body);
        throw Exception(err ?? 'Transfer declined (${resp.statusCode})');
      }
      final data = jsonDecode(body) as Map<String, dynamic>;
      sessionId = (data['sessionId'] ?? '').toString();
      token = (data['token'] ?? '').toString();
    } finally {
      requestClient.close(force: true);
    }

    for (final file in files) {
      if (_cancelledSessions.contains(sessionId)) {
        onProgress(ActiveTransfer(
          id: _uuid.v4(),
          sessionId: sessionId,
          peerName: target.alias,
          peerIp: target.ip,
          direction: TransferDirection.send,
          name: file.name,
          totalBytes: file.size,
          status: TransferStatus.cancelled,
          startedAt: DateTime.now(),
        ));
        continue;
      }

      await _uploadSingleFile(
        target: target,
        sessionId: sessionId,
        token: token,
        staged: file,
        onProgress: onProgress,
        onHistory: onHistory,
      );
    }

    _cancelledSessions.remove(sessionId);
  }

  Future<void> _uploadSingleFile({
    required DeviceInfo target,
    required String sessionId,
    required String token,
    required StagedFile staged,
    required void Function(ActiveTransfer transfer) onProgress,
    required void Function(HistoryEntry entry) onHistory,
  }) async {
    final transferId = _uuid.v4();
    final diskFile = File(staged.path);
    final totalBytes = await diskFile.length();
    var transfer = ActiveTransfer(
      id: transferId,
      sessionId: sessionId,
      peerName: target.alias,
      peerIp: target.ip,
      direction: TransferDirection.send,
      name: staged.name,
      totalBytes: totalBytes,
      status: TransferStatus.transferring,
      startedAt: DateTime.now(),
    );
    onProgress(transfer);

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    final sw = Stopwatch()..start();
    var sent = 0;
    var lastEmitMs = 0;

    try {
      final uri = Uri.parse(
        '${target.baseUrl}/api/transfer/upload'
        '?sessionId=${Uri.encodeQueryComponent(sessionId)}'
        '&fileId=${Uri.encodeQueryComponent(staged.id)}'
        '&token=${Uri.encodeQueryComponent(token)}',
      );
      final req = await client.postUrl(uri);
      req.headers.set(HttpHeaders.contentTypeHeader, staged.mimeType);
      req.headers.set('X-File-Name', Uri.encodeComponent(staged.name));
      req.headers.set(
        'X-Relative-Path',
        Uri.encodeComponent(staged.relativePath),
      );
      req.headers.set('X-File-Size', totalBytes.toString());
      req.contentLength = totalBytes;

      await for (final chunk in diskFile.openRead()) {
        if (_cancelledSessions.contains(sessionId)) {
          throw _CancelException();
        }
        req.add(chunk);
        sent += chunk.length;
        final elapsedMs = sw.elapsedMilliseconds;
        if (elapsedMs - lastEmitMs >= 120) {
          lastEmitMs = elapsedMs;
          final speed = elapsedMs > 0 ? (sent / (elapsedMs / 1000.0)) : 0.0;
          transfer = transfer.copyWith(
            bytesTransferred: sent,
            speedBytesPerSec: speed,
          );
          onProgress(transfer);
        }
      }

      final resp = await req.close();
      await resp.drain<void>();
      sw.stop();

      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        throw Exception('Upload failed (${resp.statusCode})');
      }

      final speed = sw.elapsedMilliseconds > 0
          ? (sent / (sw.elapsedMilliseconds / 1000.0))
          : 0.0;
      onProgress(transfer.copyWith(
        bytesTransferred: totalBytes,
        speedBytesPerSec: speed,
        status: TransferStatus.completed,
      ));
      onHistory(HistoryEntry(
        id: transferId,
        direction: TransferDirection.send,
        kind: EntryKind.file,
        title: staged.name,
        peerName: target.alias,
        peerIp: target.ip,
        size: totalBytes,
        timestamp: DateTime.now(),
        success: true,
        localPath: staged.path,
      ));
    } on _CancelException {
      onProgress(transfer.copyWith(
        status: TransferStatus.cancelled,
        bytesTransferred: sent,
      ));
    } catch (e) {
      onProgress(transfer.copyWith(
        status: TransferStatus.failed,
        error: e.toString(),
      ));
      onHistory(HistoryEntry(
        id: transferId,
        direction: TransferDirection.send,
        kind: EntryKind.file,
        title: staged.name,
        peerName: target.alias,
        peerIp: target.ip,
        size: totalBytes,
        timestamp: DateTime.now(),
        success: false,
        error: e.toString(),
      ));
    } finally {
      client.close(force: true);
    }
  }

  String? _extractError(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic> && decoded['error'] != null) {
        return decoded['error'].toString();
      }
    } catch (_) {}
    return null;
  }
}

class _CancelException implements Exception {}

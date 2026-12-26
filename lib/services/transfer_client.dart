import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:uuid/uuid.dart';

import '../models/models.dart';

class TransferBatchResult {
  final int succeeded;
  final int failed;
  final int cancelled;
  final String? lastError;

  const TransferBatchResult({
    required this.succeeded,
    required this.failed,
    required this.cancelled,
    this.lastError,
  });
}

class TransferClient {
  final _uuid = const Uuid();
  final Set<String> _cancelledSessions = {};

  void cancelSession(String sessionId) {
    _cancelledSessions.add(sessionId);
  }

  String _friendlyError(Object e, DeviceInfo target) {
    if (e is TimeoutException) {
      return 'Connection timed out reaching ${target.alias} (${target.ip}:${target.port}). '
          'If sending to Windows PC, allow PulseDrop in Windows Firewall.';
    }
    if (e is SocketException) {
      return 'Cannot reach ${target.alias} (${target.ip}:${target.port}). '
          'Check that Receiver is ON and Windows Firewall allows TCP ${target.port}.';
    }
    return e.toString().replaceFirst('Exception: ', '');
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
    } catch (e) {
      throw Exception(_friendlyError(e, target));
    } finally {
      client.close(force: true);
    }
  }

  Future<TransferBatchResult> sendFiles({
    required DeviceInfo self,
    required DeviceInfo target,
    required List<StagedFile> files,
    String? pin,
    required void Function(ActiveTransfer transfer) onProgress,
    required void Function(HistoryEntry entry) onHistory,
  }) async {
    if (files.isEmpty) {
      return const TransferBatchResult(succeeded: 0, failed: 0, cancelled: 0);
    }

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
    } catch (e) {
      throw Exception(_friendlyError(e, target));
    } finally {
      requestClient.close(force: true);
    }

    var succeeded = 0;
    var failed = 0;
    var cancelled = 0;
    String? lastError;

    for (final file in files) {
      if (_cancelledSessions.contains(sessionId)) {
        cancelled++;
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

      final outcome = await _uploadSingleFile(
        target: target,
        sessionId: sessionId,
        token: token,
        staged: file,
        onProgress: onProgress,
        onHistory: onHistory,
      );
      if (outcome == TransferStatus.completed) {
        succeeded++;
      } else if (outcome == TransferStatus.cancelled) {
        cancelled++;
      } else {
        failed++;
        lastError = 'Some files failed to upload';
      }
    }

    _cancelledSessions.remove(sessionId);
    return TransferBatchResult(
      succeeded: succeeded,
      failed: failed,
      cancelled: cancelled,
      lastError: lastError,
    );
  }

  Future<TransferStatus> _uploadSingleFile({
    required DeviceInfo target,
    required String sessionId,
    required String token,
    required StagedFile staged,
    required void Function(ActiveTransfer transfer) onProgress,
    required void Function(HistoryEntry entry) onHistory,
  }) async {
    final transferId = _uuid.v4();
    final diskFile = File(staged.path);
    int totalBytes;
    try {
      totalBytes = await diskFile.length();
    } catch (e) {
      final msg = 'Cannot read file ${staged.name}: $e';
      onProgress(ActiveTransfer(
        id: transferId,
        sessionId: sessionId,
        peerName: target.alias,
        peerIp: target.ip,
        direction: TransferDirection.send,
        name: staged.name,
        totalBytes: staged.size,
        status: TransferStatus.failed,
        error: msg,
        startedAt: DateTime.now(),
      ));
      return TransferStatus.failed;
    }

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
    var sinceFlush = 0;
    var lastEmitMs = 0;

    try {
      final uri = Uri.parse(
        '${target.baseUrl}/api/transfer/upload'
        '?sessionId=${Uri.encodeQueryComponent(sessionId)}'
        '&fileId=${Uri.encodeQueryComponent(staged.id)}'
        '&token=${Uri.encodeQueryComponent(token)}',
      );
      final req = await client.postUrl(uri);
      req.bufferOutput = false;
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
        sinceFlush += chunk.length;
        // Periodic flush avoids buffering huge videos into memory on phones.
        if (sinceFlush >= 1024 * 1024) {
          sinceFlush = 0;
          await req.flush();
        }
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

      final resp = await req.close().timeout(const Duration(seconds: 30));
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
      return TransferStatus.completed;
    } on _CancelException {
      onProgress(transfer.copyWith(
        status: TransferStatus.cancelled,
        bytesTransferred: sent,
      ));
      return TransferStatus.cancelled;
    } catch (e) {
      final msg = _friendlyError(e, target);
      onProgress(transfer.copyWith(
        status: TransferStatus.failed,
        error: msg,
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
        error: msg,
      ));
      return TransferStatus.failed;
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

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../models/models.dart';
import '../utils/formatters.dart';
import 'web_portal.dart';

class _AuthorizedSession {
  final String sessionId;
  final String token;
  final DeviceInfo sender;
  final Map<String, OfferedFile> expectedFiles;
  final DateTime createdAt;

  _AuthorizedSession({
    required this.sessionId,
    required this.token,
    required this.sender,
    required this.expectedFiles,
    required this.createdAt,
  });
}

class TransferServer {
  HttpServer? _server;
  final Map<String, _AuthorizedSession> _sessions = {};
  final _uuid = const Uuid();
  String _portalDownloadToken = '';

  final DeviceInfo Function() selfProvider;
  final String Function() saveDirProvider;
  final bool Function() pinEnabledProvider;
  final String Function() pinCodeProvider;
  final List<StagedFile> Function() sharedFilesProvider;
  final bool Function(String deviceId) isTrustedProvider;
  final bool Function() autoAcceptTrustedProvider;
  final Future<bool> Function(PendingOffer offer) onApprovalRequest;
  final void Function(DeviceInfo peer) onPeerSeen;
  final void Function(ActiveTransfer transfer) onTransferUpdate;
  final void Function(HistoryEntry entry) onHistoryAdded;
  final void Function(String text, DeviceInfo sender) onTextReceived;

  TransferServer({
    required this.selfProvider,
    required this.saveDirProvider,
    required this.pinEnabledProvider,
    required this.pinCodeProvider,
    required this.sharedFilesProvider,
    required this.isTrustedProvider,
    required this.autoAcceptTrustedProvider,
    required this.onApprovalRequest,
    required this.onPeerSeen,
    required this.onTransferUpdate,
    required this.onHistoryAdded,
    required this.onTextReceived,
  }) {
    _portalDownloadToken = _uuid.v4().replaceAll('-', '').substring(0, 12);
  }

  bool get isRunning => _server != null;
  int? get boundPort => _server?.port;
  String get downloadToken => _portalDownloadToken;

  Future<bool> start(int port) async {
    await stop();
    try {
      _server = await HttpServer.bind(
        InternetAddress.anyIPv4,
        port,
        shared: true,
      );
      _server!.listen(_handleRequest, onError: (_) {});
      return true;
    } catch (_) {
      _server = null;
      return false;
    }
  }

  Future<void> stop() async {
    final s = _server;
    _server = null;
    if (s != null) {
      await s.close(force: true);
    }
    _sessions.clear();
  }

  Future<void> _handleRequest(HttpRequest req) async {
    _setCorsHeaders(req.response);
    if (req.method == 'OPTIONS') {
      req.response.statusCode = HttpStatus.noContent;
      await req.response.close();
      return;
    }

    final path = req.uri.path;
    try {
      if (req.method == 'GET' && path == '/') {
        await _handlePortal(req);
      } else if (req.method == 'GET' && path == '/api/info') {
        _sendJson(req.response, HttpStatus.ok, selfProvider().toJson());
      } else if (req.method == 'POST' && path == '/api/register') {
        await _handleRegister(req);
      } else if (req.method == 'POST' && path == '/api/pair/verify') {
        await _handleVerifyPin(req);
      } else if (req.method == 'POST' && path == '/api/transfer/request') {
        await _handleTransferRequest(req);
      } else if (req.method == 'POST' && path == '/api/transfer/upload') {
        await _handleUpload(req);
      } else if (req.method == 'POST' && path == '/api/clipboard') {
        await _handleClipboard(req);
      } else if (req.method == 'GET' && path.startsWith('/download/')) {
        await _handleDownload(req);
      } else {
        _sendJson(req.response, HttpStatus.notFound, {'error': 'Not found'});
      }
    } catch (e) {
      try {
        _sendJson(req.response, HttpStatus.internalServerError, {
          'error': e.toString(),
        });
      } catch (_) {}
    }
  }

  Future<void> _handlePortal(HttpRequest req) async {
    final html = buildWebPortalHtml(
      host: selfProvider(),
      sharedFiles: sharedFilesProvider(),
      downloadToken: _portalDownloadToken,
      requiresPin: pinEnabledProvider(),
    );
    req.response.statusCode = HttpStatus.ok;
    req.response.headers.contentType = ContentType.html;
    req.response.write(html);
    await req.response.close();
  }

  Future<void> _handleRegister(HttpRequest req) async {
    final body = await _readJson(req);
    final remoteIp = req.connectionInfo?.remoteAddress.address ?? 'unknown';
    final self = selfProvider();

    if (body['protocol'] == 'pulsedrop-1') {
      final id = (body['id'] ?? '').toString();
      if (id.isNotEmpty && id != self.id) {
        final peer = DeviceInfo.fromJson(body, fallbackIp: remoteIp);
        if (peer.platform != 'web' && peer.port > 0) {
          onPeerSeen(peer);
        }
      }
    }

    _sendJson(req.response, HttpStatus.ok, self.toJson());
  }

  Future<void> _handleVerifyPin(HttpRequest req) async {
    final body = await _readJson(req);
    final pin = (body['pin'] ?? '').toString().trim();
    if (!pinEnabledProvider() || pin == pinCodeProvider()) {
      _sendJson(req.response, HttpStatus.ok, {'ok': true});
    } else {
      _sendJson(req.response, HttpStatus.forbidden, {'error': 'Invalid PIN'});
    }
  }

  Future<void> _handleTransferRequest(HttpRequest req) async {
    final body = await _readJson(req);
    final remoteIp = req.connectionInfo?.remoteAddress.address ?? 'unknown';

    final senderJson = body['sender'];
    final sender = senderJson is Map<String, dynamic>
        ? DeviceInfo.fromJson(senderJson, fallbackIp: remoteIp)
        : DeviceInfo(
            id: 'peer-$remoteIp',
            alias: 'Device ($remoteIp)',
            platform: 'unknown',
            ip: remoteIp,
            port: 53317,
            lastSeen: DateTime.now(),
          );
    if (sender.platform != 'web' && sender.port > 0) {
      onPeerSeen(sender);
    }

    final trusted = isTrustedProvider(sender.id);
    final pin = (body['pin'] ?? '').toString().trim();
    if (pinEnabledProvider() && !trusted && pin != pinCodeProvider()) {
      _sendJson(req.response, HttpStatus.forbidden, {
        'error': 'Invalid or missing device PIN',
      });
      return;
    }

    final filesRaw = body['files'] as List<dynamic>? ?? [];
    final offeredFiles = filesRaw
        .whereType<Map<String, dynamic>>()
        .map(OfferedFile.fromJson)
        .toList();

    if (offeredFiles.isEmpty) {
      _sendJson(req.response, HttpStatus.badRequest, {
        'error': 'No files specified',
      });
      return;
    }

    final sessionId = _uuid.v4();
    bool accepted;
    if (trusted && autoAcceptTrustedProvider()) {
      accepted = true;
    } else {
      final offer = PendingOffer(
        sessionId: sessionId,
        sender: sender,
        files: offeredFiles,
        createdAt: DateTime.now(),
        decision: Completer<bool>(),
      );
      accepted = await onApprovalRequest(offer);
    }

    if (!accepted) {
      _sendJson(req.response, HttpStatus.forbidden, {
        'error': 'Transfer declined by receiver',
      });
      return;
    }

    final token = _uuid.v4().replaceAll('-', '');
    _sessions[sessionId] = _AuthorizedSession(
      sessionId: sessionId,
      token: token,
      sender: sender,
      expectedFiles: {for (final f in offeredFiles) f.id: f},
      createdAt: DateTime.now(),
    );

    _sendJson(req.response, HttpStatus.ok, {
      'accepted': true,
      'sessionId': sessionId,
      'token': token,
    });
  }

  Future<void> _handleUpload(HttpRequest req) async {
    final sessionId = req.uri.queryParameters['sessionId'] ?? '';
    final fileId = req.uri.queryParameters['fileId'] ?? '';
    final token = req.uri.queryParameters['token'] ?? '';

    final session = _sessions[sessionId];
    if (session == null || session.token != token) {
      _sendJson(req.response, HttpStatus.forbidden, {
        'error': 'Invalid or expired transfer session',
      });
      return;
    }

    final offered = session.expectedFiles[fileId];
    final headerName = req.headers.value('x-file-name');
    final headerRel = req.headers.value('x-relative-path');
    final headerSize = int.tryParse(req.headers.value('x-file-size') ?? '');

    final rawName = offered?.name ??
        (headerName != null ? Uri.decodeComponent(headerName) : 'file');
    final rawRel = offered?.relativePath ??
        (headerRel != null ? Uri.decodeComponent(headerRel) : rawName);
    final totalSize = offered?.size ?? headerSize ?? req.contentLength;

    final safeRel = sanitizeRelativePath(rawRel);
    final baseDir = saveDirProvider();
    final targetFile = await _uniqueFile(p.join(baseDir, safeRel));
    await targetFile.parent.create(recursive: true);

    final transferId = _uuid.v4();
    final startedAt = DateTime.now();
    var transfer = ActiveTransfer(
      id: transferId,
      sessionId: sessionId,
      peerName: session.sender.alias,
      peerIp: session.sender.ip,
      direction: TransferDirection.receive,
      name: p.basename(targetFile.path),
      totalBytes: totalSize > 0 ? totalSize : 0,
      status: TransferStatus.transferring,
      startedAt: startedAt,
    );
    onTransferUpdate(transfer);

    IOSink? sink;
    var received = 0;
    var lastEmitMs = 0;
    final sw = Stopwatch()..start();

    try {
      sink = targetFile.openWrite();
      await for (final chunk in req) {
        sink.add(chunk);
        received += chunk.length;
        final elapsedMs = sw.elapsedMilliseconds;
        if (elapsedMs - lastEmitMs >= 120) {
          lastEmitMs = elapsedMs;
          final speed = elapsedMs > 0 ? (received / (elapsedMs / 1000.0)) : 0.0;
          transfer = transfer.copyWith(
            bytesTransferred: received,
            speedBytesPerSec: speed,
          );
          onTransferUpdate(transfer);
        }
      }
      await sink.flush();
      await sink.close();
      sink = null;
      sw.stop();

      final speed = sw.elapsedMilliseconds > 0
          ? (received / (sw.elapsedMilliseconds / 1000.0))
          : 0.0;
      transfer = transfer.copyWith(
        bytesTransferred: received,
        speedBytesPerSec: speed,
        status: TransferStatus.completed,
        savedPath: targetFile.path,
      );
      onTransferUpdate(transfer);

      onHistoryAdded(HistoryEntry(
        id: transferId,
        direction: TransferDirection.receive,
        kind: EntryKind.file,
        title: p.basename(targetFile.path),
        peerName: session.sender.alias,
        peerIp: session.sender.ip,
        size: received,
        timestamp: DateTime.now(),
        success: true,
        localPath: targetFile.path,
      ));

      _sendJson(req.response, HttpStatus.ok, {
        'ok': true,
        'savedName': p.basename(targetFile.path),
        'bytes': received,
      });
    } catch (e) {
      await sink?.close();
      try {
        if (await targetFile.exists()) await targetFile.delete();
      } catch (_) {}
      transfer = transfer.copyWith(
        status: TransferStatus.failed,
        error: e.toString(),
      );
      onTransferUpdate(transfer);
      onHistoryAdded(HistoryEntry(
        id: transferId,
        direction: TransferDirection.receive,
        kind: EntryKind.file,
        title: rawName,
        peerName: session.sender.alias,
        peerIp: session.sender.ip,
        size: totalSize > 0 ? totalSize : received,
        timestamp: DateTime.now(),
        success: false,
        error: e.toString(),
      ));
      _sendJson(req.response, HttpStatus.internalServerError, {
        'error': e.toString(),
      });
    }
  }

  Future<void> _handleClipboard(HttpRequest req) async {
    final body = await _readJson(req);
    final remoteIp = req.connectionInfo?.remoteAddress.address ?? 'unknown';
    final text = (body['text'] ?? '').toString();
    if (text.trim().isEmpty) {
      _sendJson(req.response, HttpStatus.badRequest, {'error': 'Empty text'});
      return;
    }

    final senderJson = body['sender'];
    final sender = senderJson is Map<String, dynamic>
        ? DeviceInfo.fromJson(senderJson, fallbackIp: remoteIp)
        : DeviceInfo(
            id: 'peer-$remoteIp',
            alias: 'Device ($remoteIp)',
            platform: 'unknown',
            ip: remoteIp,
            port: 53317,
            lastSeen: DateTime.now(),
          );
    if (sender.platform != 'web' && sender.port > 0) {
      onPeerSeen(sender);
    }

    final trusted = isTrustedProvider(sender.id);
    final pin = (body['pin'] ?? '').toString().trim();
    if (pinEnabledProvider() && !trusted && pin != pinCodeProvider()) {
      _sendJson(req.response, HttpStatus.forbidden, {
        'error': 'Invalid or missing device PIN',
      });
      return;
    }

    onTextReceived(text, sender);
    onHistoryAdded(HistoryEntry(
      id: _uuid.v4(),
      direction: TransferDirection.receive,
      kind: EntryKind.text,
      title: text.length > 64 ? '${text.substring(0, 64)}…' : text,
      peerName: sender.alias,
      peerIp: sender.ip,
      size: utf8.encode(text).length,
      timestamp: DateTime.now(),
      success: true,
      textContent: text,
    ));

    _sendJson(req.response, HttpStatus.ok, {'ok': true});
  }

  Future<void> _handleDownload(HttpRequest req) async {
    final segments = req.uri.pathSegments;
    // /download/<token>/<fileId>
    if (segments.length < 3 || segments[1] != _portalDownloadToken) {
      _sendJson(req.response, HttpStatus.forbidden, {'error': 'Invalid link'});
      return;
    }
    final fileId = segments[2];
    final shared = sharedFilesProvider().where((f) => f.id == fileId).toList();
    if (shared.isEmpty) {
      _sendJson(req.response, HttpStatus.notFound, {'error': 'File not found'});
      return;
    }
    final file = File(shared.first.path);
    if (!await file.exists()) {
      _sendJson(req.response, HttpStatus.notFound, {'error': 'File missing'});
      return;
    }

    req.response.statusCode = HttpStatus.ok;
    req.response.headers.set(
      HttpHeaders.contentTypeHeader,
      shared.first.mimeType,
    );
    req.response.headers.set(
      HttpHeaders.contentDisposition,
      'attachment; filename="${sanitizeFilename(shared.first.name)}"',
    );
    final length = await file.length();
    req.response.headers.contentLength = length;
    await req.response.addStream(file.openRead());
    await req.response.close();
  }

  Future<File> _uniqueFile(String targetPath) async {
    final candidate = File(targetPath);
    if (!await candidate.exists()) return candidate;
    final dir = p.dirname(targetPath);
    final base = p.basenameWithoutExtension(targetPath);
    final ext = p.extension(targetPath);
    var counter = 1;
    while (true) {
      final next = File(p.join(dir, '$base ($counter)$ext'));
      if (!await next.exists()) return next;
      counter++;
    }
  }

  Future<Map<String, dynamic>> _readJson(HttpRequest req) async {
    final raw = await utf8.decoder.bind(req).join();
    if (raw.isEmpty) return {};
    final decoded = jsonDecode(raw);
    return decoded is Map<String, dynamic> ? decoded : {};
  }

  void _sendJson(HttpResponse resp, int code, Map<String, dynamic> data) {
    resp.statusCode = code;
    resp.headers.contentType = ContentType.json;
    resp.write(jsonEncode(data));
    resp.close();
  }

  void _setCorsHeaders(HttpResponse resp) {
    resp.headers.set('Access-Control-Allow-Origin', '*');
    resp.headers.set('Access-Control-Allow-Methods', 'GET, POST, OPTIONS');
    resp.headers.set(
      'Access-Control-Allow-Headers',
      'Content-Type, X-File-Name, X-Relative-Path, X-File-Size',
    );
  }
}

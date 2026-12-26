import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:mime/mime.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../models/models.dart';
import 'discovery_service.dart';
import 'network_utils.dart';
import 'settings_service.dart';
import 'transfer_client.dart';
import 'transfer_server.dart';

class AppController extends ChangeNotifier {
  final SettingsService settings = SettingsService();
  final DiscoveryService discovery = DiscoveryService();
  final TransferClient _client = TransferClient();
  late final TransferServer server;
  final _uuid = const Uuid();

  String localIp = '127.0.0.1';
  List<String> allIps = const ['127.0.0.1'];
  bool isInitialized = false;
  bool serverRunning = false;
  bool isScanning = false;

  List<DeviceInfo> nearbyDevices = [];
  final List<StagedFile> stagedFiles = [];
  final List<ActiveTransfer> activeTransfers = [];
  final List<PendingOffer> pendingOffers = [];

  final StreamController<String> _toastController =
      StreamController<String>.broadcast();
  Stream<String> get toastStream => _toastController.stream;

  final StreamController<Map<String, dynamic>> _textEventController =
      StreamController<Map<String, dynamic>>.broadcast();
  Stream<Map<String, dynamic>> get textEventStream => _textEventController.stream;

  StreamSubscription<List<DeviceInfo>>? _peersSub;

  AppController() {
    server = TransferServer(
      selfProvider: () => selfDevice,
      saveDirProvider: () => settings.saveDir,
      pinEnabledProvider: () => settings.pinEnabled,
      pinCodeProvider: () => settings.pinCode,
      sharedFilesProvider: () => List.unmodifiable(stagedFiles),
      isTrustedProvider: (id) => settings.isTrusted(id),
      autoAcceptTrustedProvider: () => settings.autoAcceptTrusted,
      onApprovalRequest: _handleIncomingOffer,
      onPeerSeen: (peer) => discovery.upsertPeer(peer),
      onTransferUpdate: _upsertActiveTransfer,
      onHistoryAdded: _recordHistory,
      onTextReceived: _handleTextReceived,
    );
  }

  DeviceInfo get selfDevice => DeviceInfo(
        id: settings.deviceId,
        alias: settings.alias,
        platform: NetworkUtils.currentPlatformName(),
        ip: localIp,
        port: server.boundPort ?? settings.port,
        requiresPin: settings.pinEnabled,
        lastSeen: DateTime.now(),
      );

  String get portalUrl => 'http://$localIp:${server.boundPort ?? settings.port}';

  int get totalStagedBytes =>
      stagedFiles.fold<int>(0, (sum, file) => sum + file.size);

  int get activeTransferCount => activeTransfers
      .where((t) =>
          t.status == TransferStatus.transferring ||
          t.status == TransferStatus.queued)
      .length;

  Future<void> init() async {
    await settings.init();
    await refreshNetwork();

    _peersSub = discovery.peersStream.listen((list) {
      nearbyDevices = list;
      notifyListeners();
    });

    await startServer();
    await discovery.start(() => selfDevice);

    isInitialized = true;
    notifyListeners();
  }

  Future<void> refreshNetwork() async {
    allIps = await NetworkUtils.getLocalIpv4Addresses();
    localIp = await NetworkUtils.getPrimaryLocalIp();
    notifyListeners();
  }

  Future<bool> startServer() async {
    final ok = await server.start(settings.port);
    serverRunning = ok;
    notifyListeners();
    if (!ok) {
      _toast('Could not bind port ${settings.port}. Try changing port in Settings.');
    }
    return ok;
  }

  Future<void> stopServer() async {
    await server.stop();
    serverRunning = false;
    notifyListeners();
  }

  Future<void> toggleServer() async {
    if (serverRunning) {
      await stopServer();
    } else {
      await startServer();
      await discovery.announce();
    }
  }

  Future<void> scanNow() async {
    if (isScanning) return;
    isScanning = true;
    notifyListeners();
    try {
      await refreshNetwork();
      await discovery.scanNow(targetPort: settings.port);
      if (nearbyDevices.isEmpty) {
        _toast('No devices found yet. Check same Wi-Fi & Windows Firewall.');
      } else {
        _toast(
          'Found ${nearbyDevices.length} nearby device${nearbyDevices.length == 1 ? '' : 's'}',
        );
      }
    } finally {
      isScanning = false;
      notifyListeners();
    }
  }

  Future<DeviceInfo?> addDeviceByIp(String rawAddress) async {
    final trimmed = rawAddress.trim();
    if (trimmed.isEmpty) return null;
    String host = trimmed;
    int port = settings.port;

    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      final uri = Uri.tryParse(trimmed);
      if (uri != null && uri.host.isNotEmpty) {
        host = uri.host;
        port = uri.hasPort ? uri.port : settings.port;
      }
    } else if (trimmed.contains(':')) {
      final parts = trimmed.split(':');
      host = parts.first.trim();
      port = int.tryParse(parts.last.trim()) ?? settings.port;
    }

    final found = await discovery.probeByIp(host, port);
    if (found != null) {
      _toast('Connected to ${found.alias}');
    } else {
      _toast('No PulseDrop device found at $host:$port');
    }
    return found;
  }

  Future<void> pickFiles() async {
    try {
      final result = await FilePicker.platform.pickFiles(allowMultiple: true);
      if (result == null) return;
      final paths = result.paths.whereType<String>().toList();
      await addPaths(paths);
    } catch (e) {
      _toast('Failed to pick files: $e');
    }
  }

  Future<void> pickFolder() async {
    try {
      final dirPath = await FilePicker.platform.getDirectoryPath();
      if (dirPath == null || dirPath.isEmpty) return;
      await addDirectory(dirPath);
    } catch (e) {
      _toast('Failed to pick folder: $e');
    }
  }

  Future<void> addPaths(List<String> paths) async {
    var added = 0;
    for (final raw in paths) {
      final type = FileSystemEntity.typeSync(raw);
      if (type == FileSystemEntityType.directory) {
        added += await _collectDirectory(raw);
      } else if (type == FileSystemEntityType.file) {
        if (await _stageSingleFile(raw, p.basename(raw))) {
          added++;
        }
      }
    }
    if (added > 0) {
      notifyListeners();
      _toast('Added $added file${added == 1 ? '' : 's'} ready to send');
    }
  }

  Future<void> addDirectory(String dirPath) async {
    final added = await _collectDirectory(dirPath);
    if (added > 0) {
      notifyListeners();
      _toast('Added folder ($added file${added == 1 ? '' : 's'})');
    } else {
      _toast('Selected folder has no files');
    }
  }

  Future<int> _collectDirectory(String dirPath) async {
    final rootDir = Directory(dirPath);
    if (!await rootDir.exists()) return 0;
    final folderName = p.basename(dirPath);
    var count = 0;
    await for (final entity in rootDir.list(recursive: true, followLinks: false)) {
      if (entity is File) {
        final relInside = p.relative(entity.path, from: dirPath);
        final rel = p.join(folderName, relInside);
        if (await _stageSingleFile(entity.path, rel)) {
          count++;
        }
      }
    }
    return count;
  }

  Future<bool> _stageSingleFile(String filePath, String relativePath) async {
    final already = stagedFiles.any((f) => f.path == filePath);
    if (already) return false;
    final f = File(filePath);
    if (!await f.exists()) return false;
    final size = await f.length();
    final name = p.basename(filePath);
    final mime = lookupMimeType(filePath) ?? 'application/octet-stream';
    stagedFiles.add(StagedFile(
      id: _uuid.v4().replaceAll('-', '').substring(0, 12),
      name: name,
      path: filePath,
      relativePath: relativePath,
      size: size,
      mimeType: mime,
    ));
    return true;
  }

  void removeStagedFile(String id) {
    stagedFiles.removeWhere((f) => f.id == id);
    notifyListeners();
  }

  void clearStagedFiles() {
    stagedFiles.clear();
    notifyListeners();
  }

  Future<void> sendStagedTo(DeviceInfo target, {String? pin}) async {
    if (stagedFiles.isEmpty) {
      _toast('Add files or a folder first');
      return;
    }
    final batch = List<StagedFile>.from(stagedFiles);
    _toast('Waiting for ${target.alias} to accept...');
    try {
      final result = await _client.sendFiles(
        self: selfDevice,
        target: target,
        files: batch,
        pin: pin,
        onProgress: _upsertActiveTransfer,
        onHistory: _recordHistory,
      );
      if (result.failed > 0) {
        _toast(
          'Sent ${result.succeeded}, failed ${result.failed} to ${target.alias}',
        );
      } else if (result.cancelled > 0 && result.succeeded == 0) {
        _toast('Transfer cancelled');
      } else {
        _toast(
          'Sent ${result.succeeded} file${result.succeeded == 1 ? '' : 's'} to ${target.alias}',
        );
      }
    } catch (e) {
      _toast('Send failed: ${e.toString().replaceFirst('Exception: ', '')}');
    }
  }

  /// Opens the received-files folder in Windows Explorer.
  Future<void> openSaveFolder() async {
    try {
      await settings.ensureSaveDirExists();
      if (Platform.isWindows) {
        await Process.run('explorer', [settings.saveDir]);
      } else if (Platform.isMacOS) {
        await Process.run('open', [settings.saveDir]);
      } else if (Platform.isLinux) {
        await Process.run('xdg-open', [settings.saveDir]);
      } else {
        await Clipboard.setData(ClipboardData(text: settings.saveDir));
        _toast('Save path copied: ${settings.saveDir}');
      }
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: settings.saveDir));
      _toast('Save path copied: ${settings.saveDir}');
    }
  }

  /// Adds Windows Firewall inbound allow rules for PulseDrop TCP & UDP ports via UAC prompt.
  Future<void> allowInWindowsFirewall() async {
    if (!Platform.isWindows) return;
    final port = settings.port;
    final psCommand =
        'Start-Process netsh -Verb RunAs -ArgumentList \'advfirewall firewall add rule name="PulseDrop TCP" dir=in action=allow protocol=TCP localport=$port profile=any\'; '
        'Start-Process netsh -Verb RunAs -ArgumentList \'advfirewall firewall add rule name="PulseDrop UDP" dir=in action=allow protocol=UDP localport=53318 profile=any\'';
    try {
      await Process.run('powershell', ['-NoProfile', '-Command', psCommand]);
      _toast('Requested Windows Firewall allow rules for TCP $port & UDP 53318');
    } catch (e) {
      final manual =
          'netsh advfirewall firewall add rule name="PulseDrop TCP" dir=in action=allow protocol=TCP localport=$port profile=any';
      await Clipboard.setData(ClipboardData(text: manual));
      _toast('Copied firewall command to clipboard');
    }
  }

  Future<bool> sendTextTo(DeviceInfo target, String text, {String? pin}) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return false;
    try {
      await _client.sendText(
        self: selfDevice,
        target: target,
        text: trimmed,
        pin: pin,
      );
      await _recordHistory(HistoryEntry(
        id: _uuid.v4(),
        direction: TransferDirection.send,
        kind: EntryKind.text,
        title: trimmed.length > 64 ? '${trimmed.substring(0, 64)}…' : trimmed,
        peerName: target.alias,
        peerIp: target.ip,
        size: trimmed.length,
        timestamp: DateTime.now(),
        success: true,
        textContent: trimmed,
      ));
      _toast('Text sent to ${target.alias}');
      return true;
    } catch (e) {
      _toast('Could not send text: ${e.toString().replaceFirst('Exception: ', '')}');
      return false;
    }
  }

  void cancelTransferSession(String sessionId) {
    _client.cancelSession(sessionId);
  }

  void clearCompletedTransfers() {
    activeTransfers.removeWhere((t) =>
        t.status == TransferStatus.completed ||
        t.status == TransferStatus.failed ||
        t.status == TransferStatus.cancelled ||
        t.status == TransferStatus.declined);
    notifyListeners();
  }

  Future<bool> _handleIncomingOffer(PendingOffer offer) async {
    pendingOffers.add(offer);
    notifyListeners();
    final accepted = await offer.decision.future.timeout(
      const Duration(seconds: 90),
      onTimeout: () => false,
    );
    pendingOffers.removeWhere((o) => o.sessionId == offer.sessionId);
    notifyListeners();
    return accepted;
  }

  Future<void> decideOffer(
    PendingOffer offer, {
    required bool accept,
    bool trustSender = false,
  }) async {
    if (trustSender && offer.sender.platform != 'web') {
      await settings.addTrusted(offer.sender);
    }
    if (!offer.decision.isCompleted) {
      offer.decision.complete(accept);
    }
    notifyListeners();
  }

  void _handleTextReceived(String text, DeviceInfo sender) {
    if (settings.autoCopyText) {
      Clipboard.setData(ClipboardData(text: text));
    }
    _textEventController.add({'text': text, 'sender': sender});
    _toast('Received text from ${sender.alias}');
  }

  void _upsertActiveTransfer(ActiveTransfer transfer) {
    final idx = activeTransfers.indexWhere((t) => t.id == transfer.id);
    if (idx >= 0) {
      activeTransfers[idx] = transfer;
    } else {
      activeTransfers.insert(0, transfer);
    }
    notifyListeners();
  }

  Future<void> _recordHistory(HistoryEntry entry) async {
    await settings.addHistory(entry);
    notifyListeners();
  }

  // Settings mutations
  Future<void> updateAlias(String alias) async {
    await settings.setAlias(alias);
    await discovery.announce();
    notifyListeners();
  }

  Future<void> updateSaveDir(String path) async {
    await settings.setSaveDir(path);
    notifyListeners();
  }

  Future<void> updatePort(int port) async {
    await settings.setPort(port);
    if (serverRunning) {
      await startServer();
    }
    await discovery.announce();
    notifyListeners();
  }

  Future<void> togglePinEnabled(bool enabled) async {
    await settings.setPinEnabled(enabled);
    await discovery.announce();
    notifyListeners();
  }

  Future<void> regeneratePin() async {
    await settings.regeneratePin();
    notifyListeners();
  }

  Future<void> toggleAutoAcceptTrusted(bool value) async {
    await settings.setAutoAcceptTrusted(value);
    notifyListeners();
  }

  Future<void> toggleAutoCopyText(bool value) async {
    await settings.setAutoCopyText(value);
    notifyListeners();
  }

  Future<void> toggleDarkMode(bool value) async {
    await settings.setDarkMode(value);
    notifyListeners();
  }

  Future<void> removeTrustedDevice(String id) async {
    await settings.removeTrusted(id);
    notifyListeners();
  }

  Future<void> removeHistoryEntry(String id) async {
    await settings.removeHistory(id);
    notifyListeners();
  }

  Future<void> clearHistory() async {
    await settings.clearHistory();
    notifyListeners();
  }

  void _toast(String message) {
    if (!_toastController.isClosed) {
      _toastController.add(message);
    }
  }

  @override
  void dispose() {
    _peersSub?.cancel();
    discovery.dispose();
    server.stop();
    _toastController.close();
    _textEventController.close();
    super.dispose();
  }
}

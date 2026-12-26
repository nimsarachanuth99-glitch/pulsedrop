import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../models/models.dart';
import 'network_utils.dart';

class DiscoveryService {
  static const String multicastGroup = '224.0.0.167';
  static const int discoveryPort = 53318;

  RawDatagramSocket? _socket;
  Timer? _announceTimer;
  Timer? _cleanupTimer;
  bool _subnetScanRunning = false;

  final Map<String, DeviceInfo> _peers = {};
  final StreamController<List<DeviceInfo>> _peersController =
      StreamController<List<DeviceInfo>>.broadcast();

  Stream<List<DeviceInfo>> get peersStream => _peersController.stream;
  List<DeviceInfo> get peers => _peers.values.toList()
    ..sort((a, b) => a.alias.toLowerCase().compareTo(b.alias.toLowerCase()));

  DeviceInfo Function()? _selfProvider;
  bool _running = false;

  bool get isRunning => _running;

  Future<void> start(DeviceInfo Function() selfProvider) async {
    if (_running) return;
    _selfProvider = selfProvider;
    _running = true;

    try {
      _socket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        discoveryPort,
        reuseAddress: true,
        reusePort: false,
      );
      _socket!.broadcastEnabled = true;

      // Join multicast on every preferred LAN interface (critical on Windows).
      final lanIfaces = await NetworkUtils.getLanInterfaces();
      final joinedIfaceNames = <String>{};
      for (final entry in lanIfaces.where((e) => e.isPreferred)) {
        if (joinedIfaceNames.add(entry.interface.name)) {
          try {
            _socket!.joinMulticast(
              InternetAddress(multicastGroup),
              entry.interface,
            );
          } catch (_) {
            // Best-effort; fallback below handles default interface.
          }
        }
      }
      if (joinedIfaceNames.isEmpty) {
        try {
          _socket!.joinMulticast(InternetAddress(multicastGroup));
        } catch (_) {}
      }

      _socket!.listen(
        _onDatagramEvent,
        onError: (_) {},
      );
    } catch (_) {
      // Even if UDP port 53318 cannot bind, HTTP subnet scan will still work.
    }

    await announce();
    // Run an immediate HTTP /24 subnet scan in background so peers appear even
    // when Wi-Fi routers or hotspots drop UDP multicast/broadcast packets.
    unawaited(scanSubnet());

    _announceTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      announce();
    });
    _cleanupTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      _pruneStalePeers();
    });
  }

  Future<void> announce({String type = 'announce'}) async {
    final socket = _socket;
    final self = _selfProvider?.call();
    if (socket == null || self == null) return;

    final payload = utf8.encode(jsonEncode({
      ...self.toJson(),
      'type': type,
    }));

    final targets = <String>{
      multicastGroup,
      '255.255.255.255',
    };

    try {
      final lanIfaces = await NetworkUtils.getLanInterfaces();
      for (final entry in lanIfaces.where((e) => e.isPreferred)) {
        targets.add(entry.broadcastAddress);
      }
    } catch (_) {}

    for (final target in targets) {
      try {
        socket.send(payload, InternetAddress(target), discoveryPort);
      } catch (_) {}
    }
  }

  void _onDatagramEvent(RawSocketEvent event) {
    if (event != RawSocketEvent.read) return;
    final datagram = _socket?.receive();
    if (datagram == null) return;

    try {
      final decoded = jsonDecode(utf8.decode(datagram.data));
      if (decoded is! Map<String, dynamic>) return;
      if (decoded['protocol'] != 'pulsedrop-1') return;

      final self = _selfProvider?.call();
      final id = (decoded['id'] ?? '').toString();
      if (id.isEmpty || (self != null && id == self.id)) return;

      final peer = DeviceInfo.fromJson(
        decoded,
        fallbackIp: datagram.address.address,
      );
      _peers[peer.id] = peer;
      _emitPeers();

      // Reply immediately (both UDP and HTTP register fallback) so both sides see each other.
      if (decoded['type'] == 'scan' && self != null) {
        final reply = utf8.encode(jsonEncode({
          ...self.toJson(),
          'type': 'announce',
        }));
        try {
          _socket?.send(reply, datagram.address, discoveryPort);
        } catch (_) {}
      }
    } catch (_) {
      // Ignore malformed packets on the LAN.
    }
  }

  /// Sends UDP multicast/broadcast scan AND runs a fast parallel HTTP /24 subnet scan.
  Future<void> scanNow({int? targetPort}) async {
    await announce(type: 'scan');
    await scanSubnet(port: targetPort);
  }

  /// Fast parallel HTTP /24 sweep using POST /api/register (instant two-way discovery).
  /// Works reliably even when routers, hotspots, or Windows block UDP multicast.
  Future<int> scanSubnet({int? port}) async {
    if (_subnetScanRunning) return 0;
    final self = _selfProvider?.call();
    if (self == null) return 0;

    _subnetScanRunning = true;
    var foundCount = 0;
    try {
      final scanPort = port ?? self.port;
      final lanIfaces = await NetworkUtils.getLanInterfaces();
      final preferred = lanIfaces.where((e) => e.isPreferred).toList();
      final toScan = preferred.isNotEmpty ? preferred : lanIfaces;

      final prefixes = <String>{};
      final ownIps = <String>{};
      for (final entry in toScan) {
        ownIps.add(entry.ip);
        final prefix = entry.subnetPrefix;
        if (prefix.isNotEmpty && !prefix.startsWith('127.')) {
          prefixes.add(prefix);
        }
      }

      // First quickly re-ping any already known peers.
      for (final peer in _peers.values.toList()) {
        unawaited(_registerWithHost(peer.ip, peer.port, self));
      }

      for (final prefix in prefixes) {
        final candidates = <String>[];
        for (var i = 1; i <= 254; i++) {
          final ip = '$prefix.$i';
          if (!ownIps.contains(ip)) candidates.add(ip);
        }

        const batchSize = 40;
        for (var start = 0; start < candidates.length; start += batchSize) {
          final end = (start + batchSize < candidates.length)
              ? start + batchSize
              : candidates.length;
          final batch = candidates.sublist(start, end);
          final results = await Future.wait(
            batch.map((ip) => _registerWithHost(ip, scanPort, self)),
          );
          for (final dev in results) {
            if (dev != null) foundCount++;
          }
        }
      }
    } catch (_) {
      // Ignore scan errors on disconnected networks.
    } finally {
      _subnetScanRunning = false;
    }
    return foundCount;
  }

  Future<DeviceInfo?> _registerWithHost(
    String host,
    int port,
    DeviceInfo self,
  ) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(milliseconds: 550);
    try {
      final uri = Uri.parse('http://$host:$port/api/register');
      final req = await client.postUrl(uri);
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode(self.toJson()));
      final resp = await req.close().timeout(const Duration(milliseconds: 700));
      if (resp.statusCode != 200) return null;
      final body = await resp.transform(utf8.decoder).join();
      final decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic>) return null;
      if (decoded['protocol'] != 'pulsedrop-1') return null;
      final id = (decoded['id'] ?? '').toString();
      if (id.isEmpty || id == self.id) return null;
      final device = DeviceInfo.fromJson(decoded, fallbackIp: host);
      upsertPeer(device);
      return device;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  void upsertPeer(DeviceInfo device) {
    final self = _selfProvider?.call();
    if (self != null && device.id == self.id) return;
    _peers[device.id] = device.copyWith(lastSeen: DateTime.now());
    _emitPeers();
  }

  Future<DeviceInfo?> probeByIp(String host, int port) async {
    final cleanHost = host.trim();
    if (cleanHost.isEmpty) return null;
    final self = _selfProvider?.call();

    // Prefer two-way /api/register so the other device adds us back immediately.
    if (self != null) {
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 4);
      try {
        final uri = Uri.parse('http://$cleanHost:$port/api/register');
        final req = await client.postUrl(uri);
        req.headers.contentType = ContentType.json;
        req.write(jsonEncode(self.toJson()));
        final resp = await req.close().timeout(const Duration(seconds: 4));
        if (resp.statusCode == 200) {
          final body = await resp.transform(utf8.decoder).join();
          final decoded = jsonDecode(body);
          if (decoded is Map<String, dynamic>) {
            final device = DeviceInfo.fromJson(decoded, fallbackIp: cleanHost);
            upsertPeer(device);
            return device;
          }
        }
      } catch (_) {
        // Fallback to GET /api/info below.
      } finally {
        client.close(force: true);
      }
    }

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 4);
    try {
      final uri = Uri.parse('http://$cleanHost:$port/api/info');
      final req = await client.getUrl(uri);
      final resp = await req.close().timeout(const Duration(seconds: 4));
      if (resp.statusCode != 200) return null;
      final body = await resp.transform(utf8.decoder).join();
      final decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic>) return null;
      final device = DeviceInfo.fromJson(decoded, fallbackIp: cleanHost);
      upsertPeer(device);
      return device;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  void _pruneStalePeers() {
    final now = DateTime.now();
    final before = _peers.length;
    _peers.removeWhere((_, peer) => now.difference(peer.lastSeen).inSeconds > 60);
    if (_peers.length != before) {
      _emitPeers();
    }
  }

  void _emitPeers() {
    if (!_peersController.isClosed) {
      _peersController.add(peers);
    }
  }

  Future<void> stop() async {
    _running = false;
    _announceTimer?.cancel();
    _cleanupTimer?.cancel();
    _socket?.close();
    _socket = null;
  }

  void dispose() {
    stop();
    _peersController.close();
  }
}

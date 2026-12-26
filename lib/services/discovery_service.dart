import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../models/models.dart';

class DiscoveryService {
  static const String multicastGroup = '224.0.0.167';
  static const int discoveryPort = 53318;

  RawDatagramSocket? _socket;
  Timer? _announceTimer;
  Timer? _cleanupTimer;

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
      try {
        _socket!.joinMulticast(InternetAddress(multicastGroup));
      } catch (_) {
        // Some Android hotspots block multicast join; broadcast still works.
      }
      _socket!.listen(
        _onDatagramEvent,
        onError: (_) {},
      );
    } catch (_) {
      // Fallback gracefully if UDP port is already bound.
    }

    await announce();
    _announceTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      announce();
    });
    _cleanupTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      _pruneStalePeers();
    });
  }

  Future<void> announce() async {
    final socket = _socket;
    final self = _selfProvider?.call();
    if (socket == null || self == null) return;

    final payload = utf8.encode(jsonEncode({
      ...self.toJson(),
      'type': 'announce',
    }));

    try {
      socket.send(payload, InternetAddress(multicastGroup), discoveryPort);
    } catch (_) {}
    try {
      socket.send(payload, InternetAddress('255.255.255.255'), discoveryPort);
    } catch (_) {}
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

      // Reply immediately if someone asked for a scan.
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

  Future<void> scanNow() async {
    final socket = _socket;
    final self = _selfProvider?.call();
    if (socket == null || self == null) return;

    final payload = utf8.encode(jsonEncode({
      ...self.toJson(),
      'type': 'scan',
    }));
    try {
      socket.send(payload, InternetAddress(multicastGroup), discoveryPort);
    } catch (_) {}
    try {
      socket.send(payload, InternetAddress('255.255.255.255'), discoveryPort);
    } catch (_) {}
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
    _peers.removeWhere((_, peer) => now.difference(peer.lastSeen).inSeconds > 20);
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

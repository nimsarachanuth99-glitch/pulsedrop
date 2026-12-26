import 'dart:io';

class LanInterface {
  final NetworkInterface interface;
  final String ip;
  final bool isPreferred;

  const LanInterface({
    required this.interface,
    required this.ip,
    required this.isPreferred,
  });

  /// Returns the /24 broadcast address (e.g. 192.168.1.255).
  String get broadcastAddress {
    final parts = ip.split('.');
    if (parts.length != 4) return '255.255.255.255';
    return '${parts[0]}.${parts[1]}.${parts[2]}.255';
  }

  /// Returns the /24 prefix (e.g. 192.168.1).
  String get subnetPrefix {
    final parts = ip.split('.');
    if (parts.length != 4) return '';
    return '${parts[0]}.${parts[1]}.${parts[2]}';
  }
}

class NetworkUtils {
  static bool _isIgnoredOrVirtual(String name) {
    final n = name.toLowerCase();
    return n.contains('virtual') ||
        n.contains('vmware') ||
        n.contains('vbox') ||
        n.contains('docker') ||
        n.contains('veth') ||
        n.contains('wsl') ||
        n.contains('hyper-v') ||
        n.contains('tunnel') ||
        n.contains('loopback') ||
        n.contains('teredo') ||
        n.contains('isatap') ||
        // Cellular / VPN interfaces on Android
        n.contains('rmnet') ||
        n.contains('ccmni') ||
        n.contains('pdp') ||
        n.contains('wwan') ||
        n.contains('tun') ||
        n.contains('ppp') ||
        n.contains('clat');
  }

  static bool _isWifiOrEthernet(String name) {
    final n = name.toLowerCase();
    return n.contains('wlan') ||
        n.contains('wi-fi') ||
        n.contains('wifi') ||
        n.contains('wireless') ||
        n.contains('eth') ||
        n.contains('en0') ||
        n.contains('en1') ||
        n.contains('local area') ||
        n.contains('swlan') ||
        n.contains('ap0') ||
        n.contains('rndis');
  }

  static Future<List<LanInterface>> getLanInterfaces() async {
    final preferred = <LanInterface>[];
    final others = <LanInterface>[];
    final fallback = <LanInterface>[];

    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      for (final iface in interfaces) {
        final ignored = _isIgnoredOrVirtual(iface.name);
        final isWifiOrEth = _isWifiOrEthernet(iface.name);
        for (final addr in iface.addresses) {
          final ip = addr.address;
          if (ip.startsWith('127.') || ip.startsWith('169.254.')) continue;
          final entry = LanInterface(
            interface: iface,
            ip: ip,
            isPreferred: !ignored,
          );
          if (ignored) {
            fallback.add(entry);
          } else if (isWifiOrEth) {
            preferred.add(entry);
          } else {
            others.add(entry);
          }
        }
      }
    } catch (_) {
      // Ignore interface query failures on restricted devices.
    }

    return [...preferred, ...others, ...fallback];
  }

  static Future<List<String>> getLocalIpv4Addresses() async {
    final entries = await getLanInterfaces();
    final ips = entries.map((e) => e.ip).toSet().toList();
    if (ips.isEmpty) {
      ips.add('127.0.0.1');
    }
    return ips;
  }

  static Future<String> getPrimaryLocalIp() async {
    final entries = await getLanInterfaces();
    // 1. Strongly prefer Wi-Fi/Ethernet RFC1918 subnets (handles hotspots too)
    for (final e in entries.where((e) => e.isPreferred)) {
      if (e.ip.startsWith('192.168.')) return e.ip;
    }
    for (final e in entries.where((e) => e.isPreferred)) {
      if (e.ip.startsWith('10.') || e.ip.startsWith('172.')) return e.ip;
    }
    if (entries.isNotEmpty) return entries.first.ip;
    return '127.0.0.1';
  }

  static String currentPlatformName() {
    if (Platform.isWindows) return 'windows';
    if (Platform.isAndroid) return 'android';
    if (Platform.isMacOS) return 'macos';
    if (Platform.isIOS) return 'ios';
    if (Platform.isLinux) return 'linux';
    return 'unknown';
  }

  static String defaultDeviceAlias() {
    try {
      final host = Platform.localHostname.trim();
      if (host.isNotEmpty && host.toLowerCase() != 'localhost') {
        return host;
      }
    } catch (_) {}
    if (Platform.isWindows) return 'Windows PC';
    if (Platform.isAndroid) return 'Android Phone';
    if (Platform.isMacOS) return 'Mac';
    if (Platform.isIOS) return 'iPhone';
    return 'PulseDrop Device';
  }
}

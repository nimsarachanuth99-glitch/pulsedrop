import 'dart:io';

class NetworkUtils {
  static Future<List<String>> getLocalIpv4Addresses() async {
    final ips = <String>[];
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      final preferred = <String>[];
      final fallback = <String>[];
      for (final iface in interfaces) {
        final name = iface.name.toLowerCase();
        final isVirtual = name.contains('virtual') ||
            name.contains('vmware') ||
            name.contains('vbox') ||
            name.contains('docker') ||
            name.contains('veth') ||
            name.contains('wsl') ||
            name.contains('hyper-v') ||
            name.contains('tunnel');
        for (final addr in iface.addresses) {
          final ip = addr.address;
          if (ip.startsWith('127.') || ip.startsWith('169.254.')) continue;
          if (isVirtual) {
            fallback.add(ip);
          } else {
            preferred.add(ip);
          }
        }
      }
      ips.addAll(preferred);
      ips.addAll(fallback);
    } catch (_) {
      // Ignore interface query failures on restricted devices.
    }
    if (ips.isEmpty) {
      ips.add('127.0.0.1');
    }
    return ips;
  }

  static Future<String> getPrimaryLocalIp() async {
    final all = await getLocalIpv4Addresses();
    // Prefer typical home/hotspot RFC1918 subnets.
    for (final ip in all) {
      if (ip.startsWith('192.168.')) return ip;
    }
    for (final ip in all) {
      if (ip.startsWith('10.')) return ip;
    }
    for (final ip in all) {
      if (ip.startsWith('172.')) return ip;
    }
    return all.first;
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

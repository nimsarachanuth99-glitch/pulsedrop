import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;

String formatBytes(int bytes) {
  if (bytes <= 0) return '0 B';
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var value = bytes.toDouble();
  var unitIndex = 0;
  while (value >= 1024 && unitIndex < units.length - 1) {
    value /= 1024;
    unitIndex++;
  }
  if (unitIndex == 0) return '$bytes B';
  return '${value.toStringAsFixed(value >= 100 ? 0 : value >= 10 ? 1 : 2)} ${units[unitIndex]}';
}

String formatSpeed(double bytesPerSec) {
  if (bytesPerSec <= 0) return '—';
  return '${formatBytes(bytesPerSec.round())}/s';
}

String formatEta(int seconds) {
  if (seconds <= 0) return 'Almost done';
  if (seconds < 60) return '${seconds}s left';
  final m = seconds ~/ 60;
  final s = seconds % 60;
  if (m < 60) return '${m}m ${s}s left';
  final h = m ~/ 60;
  return '${h}h ${m % 60}m left';
}

String formatTimestamp(DateTime dt) {
  final now = DateTime.now();
  final diff = now.difference(dt);
  if (diff.inSeconds < 45) return 'Just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
  if (diff.inHours < 24 && dt.day == now.day) {
    return DateFormat('HH:mm').format(dt);
  }
  if (diff.inDays < 7) {
    return DateFormat('EEE HH:mm').format(dt);
  }
  return DateFormat('MMM d, HH:mm').format(dt);
}

bool looksLikeUrl(String text) {
  final trimmed = text.trim();
  final uri = Uri.tryParse(trimmed);
  if (uri == null) return false;
  return (uri.scheme == 'http' || uri.scheme == 'https') && uri.host.isNotEmpty;
}

/// Sanitizes a relative file path to block directory traversal and invalid characters.
String sanitizeRelativePath(String rawPath) {
  final unified = rawPath.replaceAll('\\', '/');
  final segments = unified
      .split('/')
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty && s != '.' && s != '..')
      .map((s) => s.replaceAll(RegExp(r'[<>:"|?*\x00-\x1F]'), '_'))
      .toList();
  if (segments.isEmpty) {
    return 'received_${DateTime.now().millisecondsSinceEpoch}';
  }
  return p.joinAll(segments);
}

String sanitizeFilename(String name) {
  final cleaned = name.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '_').trim();
  if (cleaned.isEmpty || cleaned == '.' || cleaned == '..') {
    return 'received_${DateTime.now().millisecondsSinceEpoch}';
  }
  return cleaned;
}

IconData platformIcon(String platform) {
  switch (platform.toLowerCase()) {
    case 'windows':
    case 'linux':
    case 'macos':
    case 'desktop':
      return Icons.desktop_windows_rounded;
    case 'android':
    case 'ios':
    case 'mobile':
      return Icons.smartphone_rounded;
    case 'web':
      return Icons.public_rounded;
    default:
      return Icons.devices_other_rounded;
  }
}

IconData fileTypeIcon(String fileName) {
  final ext = p.extension(fileName).toLowerCase();
  if (const ['.jpg', '.jpeg', '.png', '.gif', '.webp', '.heic', '.svg', '.bmp']
      .contains(ext)) {
    return Icons.image_rounded;
  }
  if (const ['.mp4', '.mkv', '.mov', '.avi', '.webm', '.wmv'].contains(ext)) {
    return Icons.videocam_rounded;
  }
  if (const ['.mp3', '.wav', '.flac', '.m4a', '.ogg', '.aac'].contains(ext)) {
    return Icons.audiotrack_rounded;
  }
  if (const ['.pdf'].contains(ext)) {
    return Icons.picture_as_pdf_rounded;
  }
  if (const ['.zip', '.rar', '.7z', '.tar', '.gz'].contains(ext)) {
    return Icons.folder_zip_rounded;
  }
  if (const ['.apk', '.exe', '.msi', '.dmg', '.deb'].contains(ext)) {
    return Icons.install_desktop_rounded;
  }
  if (const ['.doc', '.docx', '.txt', '.md', '.rtf', '.xls', '.xlsx', '.ppt', '.pptx']
      .contains(ext)) {
    return Icons.description_rounded;
  }
  if (const ['.dart', '.js', '.ts', '.py', '.java', '.kt', '.json', '.xml', '.html', '.css']
      .contains(ext)) {
    return Icons.code_rounded;
  }
  return Icons.insert_drive_file_rounded;
}

Color fileTypeColor(String fileName) {
  final ext = p.extension(fileName).toLowerCase();
  if (const ['.jpg', '.jpeg', '.png', '.gif', '.webp', '.heic', '.svg', '.bmp']
      .contains(ext)) {
    return const Color(0xFFEC4899);
  }
  if (const ['.mp4', '.mkv', '.mov', '.avi', '.webm', '.wmv'].contains(ext)) {
    return const Color(0xFF8B5CF6);
  }
  if (const ['.mp3', '.wav', '.flac', '.m4a', '.ogg', '.aac'].contains(ext)) {
    return const Color(0xFFF59E0B);
  }
  if (const ['.pdf'].contains(ext)) {
    return const Color(0xFFEF4444);
  }
  if (const ['.zip', '.rar', '.7z', '.tar', '.gz'].contains(ext)) {
    return const Color(0xFF14B8A6);
  }
  if (const ['.apk', '.exe', '.msi', '.dmg', '.deb'].contains(ext)) {
    return const Color(0xFF22C55E);
  }
  return const Color(0xFF6366F1);
}

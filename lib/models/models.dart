import 'dart:async';
import 'dart:convert';

enum TransferDirection { send, receive }

enum TransferStatus {
  waitingApproval,
  queued,
  transferring,
  completed,
  failed,
  cancelled,
  declined,
}

enum EntryKind { file, folder, text }

class DeviceInfo {
  final String id;
  final String alias;
  final String platform;
  final String ip;
  final int port;
  final bool requiresPin;
  final DateTime lastSeen;

  const DeviceInfo({
    required this.id,
    required this.alias,
    required this.platform,
    required this.ip,
    required this.port,
    this.requiresPin = false,
    required this.lastSeen,
  });

  String get baseUrl => 'http://$ip:$port';

  String get endpoint => '$ip:$port';

  bool get isDesktop =>
      platform.toLowerCase() == 'windows' ||
      platform.toLowerCase() == 'macos' ||
      platform.toLowerCase() == 'linux';

  DeviceInfo copyWith({
    String? id,
    String? alias,
    String? platform,
    String? ip,
    int? port,
    bool? requiresPin,
    DateTime? lastSeen,
  }) {
    return DeviceInfo(
      id: id ?? this.id,
      alias: alias ?? this.alias,
      platform: platform ?? this.platform,
      ip: ip ?? this.ip,
      port: port ?? this.port,
      requiresPin: requiresPin ?? this.requiresPin,
      lastSeen: lastSeen ?? this.lastSeen,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'alias': alias,
        'platform': platform,
        'ip': ip,
        'port': port,
        'requiresPin': requiresPin,
        'protocol': 'pulsedrop-1',
      };

  factory DeviceInfo.fromJson(Map<String, dynamic> json, {String? fallbackIp}) {
    return DeviceInfo(
      id: (json['id'] ?? '').toString(),
      alias: (json['alias'] ?? 'Unknown Device').toString(),
      platform: (json['platform'] ?? 'unknown').toString(),
      ip: (fallbackIp ?? json['ip'] ?? '').toString(),
      port: (json['port'] as num?)?.toInt() ?? 53317,
      requiresPin: json['requiresPin'] == true,
      lastSeen: DateTime.now(),
    );
  }
}

class StagedFile {
  final String id;
  final String name;
  final String path;
  final String relativePath;
  final int size;
  final String mimeType;

  const StagedFile({
    required this.id,
    required this.name,
    required this.path,
    required this.relativePath,
    required this.size,
    required this.mimeType,
  });

  Map<String, dynamic> toOfferJson() => {
        'id': id,
        'name': name,
        'relativePath': relativePath,
        'size': size,
        'mimeType': mimeType,
      };
}

class OfferedFile {
  final String id;
  final String name;
  final String relativePath;
  final int size;
  final String mimeType;

  const OfferedFile({
    required this.id,
    required this.name,
    required this.relativePath,
    required this.size,
    required this.mimeType,
  });

  factory OfferedFile.fromJson(Map<String, dynamic> json) => OfferedFile(
        id: (json['id'] ?? '').toString(),
        name: (json['name'] ?? 'file').toString(),
        relativePath: (json['relativePath'] ?? json['name'] ?? 'file').toString(),
        size: (json['size'] as num?)?.toInt() ?? 0,
        mimeType: (json['mimeType'] ?? 'application/octet-stream').toString(),
      );
}

class PendingOffer {
  final String sessionId;
  final DeviceInfo sender;
  final List<OfferedFile> files;
  final String? text;
  final DateTime createdAt;
  final Completer<bool> decision;

  PendingOffer({
    required this.sessionId,
    required this.sender,
    required this.files,
    this.text,
    required this.createdAt,
    required this.decision,
  });

  int get totalBytes => files.fold(0, (sum, f) => sum + f.size);
  bool get isText => text != null && files.isEmpty;
}

class ActiveTransfer {
  final String id;
  final String sessionId;
  final String peerName;
  final String peerIp;
  final TransferDirection direction;
  final String name;
  final int totalBytes;
  final int bytesTransferred;
  final double speedBytesPerSec;
  final TransferStatus status;
  final String? error;
  final String? savedPath;
  final DateTime startedAt;
  final bool isCancelRequested;

  const ActiveTransfer({
    required this.id,
    required this.sessionId,
    required this.peerName,
    required this.peerIp,
    required this.direction,
    required this.name,
    required this.totalBytes,
    this.bytesTransferred = 0,
    this.speedBytesPerSec = 0,
    this.status = TransferStatus.queued,
    this.error,
    this.savedPath,
    required this.startedAt,
    this.isCancelRequested = false,
  });

  double get progress {
    if (totalBytes <= 0) return status == TransferStatus.completed ? 1.0 : 0.0;
    return (bytesTransferred / totalBytes).clamp(0.0, 1.0);
  }

  int get etaSeconds {
    if (speedBytesPerSec <= 10 || bytesTransferred >= totalBytes) return 0;
    return ((totalBytes - bytesTransferred) / speedBytesPerSec).ceil();
  }

  ActiveTransfer copyWith({
    int? bytesTransferred,
    double? speedBytesPerSec,
    TransferStatus? status,
    String? error,
    String? savedPath,
    bool? isCancelRequested,
  }) {
    return ActiveTransfer(
      id: id,
      sessionId: sessionId,
      peerName: peerName,
      peerIp: peerIp,
      direction: direction,
      name: name,
      totalBytes: totalBytes,
      bytesTransferred: bytesTransferred ?? this.bytesTransferred,
      speedBytesPerSec: speedBytesPerSec ?? this.speedBytesPerSec,
      status: status ?? this.status,
      error: error ?? this.error,
      savedPath: savedPath ?? this.savedPath,
      startedAt: startedAt,
      isCancelRequested: isCancelRequested ?? this.isCancelRequested,
    );
  }
}

class HistoryEntry {
  final String id;
  final TransferDirection direction;
  final EntryKind kind;
  final String title;
  final String peerName;
  final String peerIp;
  final int size;
  final DateTime timestamp;
  final bool success;
  final String? localPath;
  final String? textContent;
  final String? error;

  const HistoryEntry({
    required this.id,
    required this.direction,
    required this.kind,
    required this.title,
    required this.peerName,
    required this.peerIp,
    required this.size,
    required this.timestamp,
    required this.success,
    this.localPath,
    this.textContent,
    this.error,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'direction': direction.name,
        'kind': kind.name,
        'title': title,
        'peerName': peerName,
        'peerIp': peerIp,
        'size': size,
        'timestamp': timestamp.toIso8601String(),
        'success': success,
        'localPath': localPath,
        'textContent': textContent,
        'error': error,
      };

  factory HistoryEntry.fromJson(Map<String, dynamic> json) => HistoryEntry(
        id: (json['id'] ?? '').toString(),
        direction: json['direction'] == 'send'
            ? TransferDirection.send
            : TransferDirection.receive,
        kind: EntryKind.values.firstWhere(
          (e) => e.name == json['kind'],
          orElse: () => EntryKind.file,
        ),
        title: (json['title'] ?? '').toString(),
        peerName: (json['peerName'] ?? 'Unknown').toString(),
        peerIp: (json['peerIp'] ?? '').toString(),
        size: (json['size'] as num?)?.toInt() ?? 0,
        timestamp: DateTime.tryParse((json['timestamp'] ?? '').toString()) ??
            DateTime.now(),
        success: json['success'] == true,
        localPath: json['localPath']?.toString(),
        textContent: json['textContent']?.toString(),
        error: json['error']?.toString(),
      );

  static String encodeList(List<HistoryEntry> entries) =>
      jsonEncode(entries.map((e) => e.toJson()).toList());

  static List<HistoryEntry> decodeList(String? raw) {
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .whereType<Map<String, dynamic>>()
          .map(HistoryEntry.fromJson)
          .toList();
    } catch (_) {
      return [];
    }
  }
}

class TrustedDevice {
  final String id;
  final String alias;
  final String platform;
  final DateTime addedAt;

  const TrustedDevice({
    required this.id,
    required this.alias,
    required this.platform,
    required this.addedAt,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'alias': alias,
        'platform': platform,
        'addedAt': addedAt.toIso8601String(),
      };

  factory TrustedDevice.fromJson(Map<String, dynamic> json) => TrustedDevice(
        id: (json['id'] ?? '').toString(),
        alias: (json['alias'] ?? 'Device').toString(),
        platform: (json['platform'] ?? 'unknown').toString(),
        addedAt: DateTime.tryParse((json['addedAt'] ?? '').toString()) ??
            DateTime.now(),
      );
}

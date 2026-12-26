import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../models/models.dart';
import 'network_utils.dart';

class SettingsService {
  static const _kDeviceId = 'pd_device_id';
  static const _kAlias = 'pd_alias';
  static const _kPort = 'pd_port';
  static const _kSaveDir = 'pd_save_dir';
  static const _kPinEnabled = 'pd_pin_enabled';
  static const _kPinCode = 'pd_pin_code';
  static const _kAutoAcceptTrusted = 'pd_auto_accept_trusted';
  static const _kAutoCopyText = 'pd_auto_copy_text';
  static const _kDarkMode = 'pd_dark_mode';
  static const _kTrusted = 'pd_trusted_devices';
  static const _kHistory = 'pd_history';

  late final SharedPreferences _prefs;

  String deviceId = '';
  String alias = '';
  int port = 53317;
  String saveDir = '';
  bool pinEnabled = false;
  String pinCode = '123456';
  bool autoAcceptTrusted = true;
  bool autoCopyText = false;
  bool darkMode = true;
  List<TrustedDevice> trustedDevices = [];
  List<HistoryEntry> history = [];

  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();

    deviceId = _prefs.getString(_kDeviceId) ?? '';
    if (deviceId.isEmpty) {
      deviceId = const Uuid().v4();
      await _prefs.setString(_kDeviceId, deviceId);
    }

    alias = _prefs.getString(_kAlias) ?? NetworkUtils.defaultDeviceAlias();
    port = _prefs.getInt(_kPort) ?? 53317;
    pinEnabled = _prefs.getBool(_kPinEnabled) ?? false;
    pinCode = _prefs.getString(_kPinCode) ?? generatePin();
    autoAcceptTrusted = _prefs.getBool(_kAutoAcceptTrusted) ?? true;
    autoCopyText = _prefs.getBool(_kAutoCopyText) ?? false;
    darkMode = _prefs.getBool(_kDarkMode) ?? true;

    final savedPath = _prefs.getString(_kSaveDir);
    if (savedPath != null && savedPath.isNotEmpty) {
      saveDir = savedPath;
    } else {
      saveDir = await _resolveDefaultSaveDir();
    }
    await ensureSaveDirExists();

    // Load trusted devices
    final rawTrusted = _prefs.getString(_kTrusted);
    if (rawTrusted != null && rawTrusted.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawTrusted) as List<dynamic>;
        trustedDevices = decoded
            .whereType<Map<String, dynamic>>()
            .map(TrustedDevice.fromJson)
            .toList();
      } catch (_) {
        trustedDevices = [];
      }
    }

    // Load history
    history = HistoryEntry.decodeList(_prefs.getString(_kHistory));
  }

  Future<String> _resolveDefaultSaveDir() async {
    try {
      if (Platform.isAndroid) {
        final publicDownloads = Directory('/storage/emulated/0/Download/PulseDrop');
        try {
          await publicDownloads.create(recursive: true);
          return publicDownloads.path;
        } catch (_) {
          final ext = await getExternalStorageDirectory();
          if (ext != null) return p.join(ext.path, 'PulseDrop');
        }
      }
      final downloads = await getDownloadsDirectory();
      if (downloads != null) {
        return p.join(downloads.path, 'PulseDrop');
      }
    } catch (_) {}
    final docs = await getApplicationDocumentsDirectory();
    return p.join(docs.path, 'PulseDrop');
  }

  Future<void> ensureSaveDirExists() async {
    try {
      final dir = Directory(saveDir);
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
    } catch (_) {
      final fallback = await getApplicationDocumentsDirectory();
      saveDir = p.join(fallback.path, 'PulseDrop');
      await Directory(saveDir).create(recursive: true);
    }
  }

  static String generatePin() {
    final rng = Random.secure();
    return (100000 + rng.nextInt(900000)).toString();
  }

  Future<void> setAlias(String value) async {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return;
    alias = trimmed;
    await _prefs.setString(_kAlias, alias);
  }

  Future<void> setPort(int value) async {
    if (value < 1024 || value > 65535) return;
    port = value;
    await _prefs.setInt(_kPort, port);
  }

  Future<void> setSaveDir(String path) async {
    saveDir = path;
    await ensureSaveDirExists();
    await _prefs.setString(_kSaveDir, saveDir);
  }

  Future<void> setPinEnabled(bool enabled) async {
    pinEnabled = enabled;
    await _prefs.setBool(_kPinEnabled, enabled);
  }

  Future<void> setPinCode(String code) async {
    pinCode = code;
    await _prefs.setString(_kPinCode, code);
  }

  Future<void> regeneratePin() async {
    await setPinCode(generatePin());
  }

  Future<void> setAutoAcceptTrusted(bool value) async {
    autoAcceptTrusted = value;
    await _prefs.setBool(_kAutoAcceptTrusted, value);
  }

  Future<void> setAutoCopyText(bool value) async {
    autoCopyText = value;
    await _prefs.setBool(_kAutoCopyText, value);
  }

  Future<void> setDarkMode(bool value) async {
    darkMode = value;
    await _prefs.setBool(_kDarkMode, value);
  }

  bool isTrusted(String id) => trustedDevices.any((d) => d.id == id);

  Future<void> addTrusted(DeviceInfo device) async {
    trustedDevices.removeWhere((d) => d.id == device.id);
    trustedDevices.insert(
      0,
      TrustedDevice(
        id: device.id,
        alias: device.alias,
        platform: device.platform,
        addedAt: DateTime.now(),
      ),
    );
    await _prefs.setString(
      _kTrusted,
      jsonEncode(trustedDevices.map((d) => d.toJson()).toList()),
    );
  }

  Future<void> removeTrusted(String id) async {
    trustedDevices.removeWhere((d) => d.id == id);
    await _prefs.setString(
      _kTrusted,
      jsonEncode(trustedDevices.map((d) => d.toJson()).toList()),
    );
  }

  Future<void> addHistory(HistoryEntry entry) async {
    history.insert(0, entry);
    if (history.length > 200) {
      history = history.take(200).toList();
    }
    await _prefs.setString(_kHistory, HistoryEntry.encodeList(history));
  }

  Future<void> removeHistory(String id) async {
    history.removeWhere((h) => h.id == id);
    await _prefs.setString(_kHistory, HistoryEntry.encodeList(history));
  }

  Future<void> clearHistory() async {
    history.clear();
    await _prefs.remove(_kHistory);
  }
}

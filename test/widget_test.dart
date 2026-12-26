import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pulsedrop/models/models.dart';
import 'package:pulsedrop/services/discovery_service.dart';
import 'package:pulsedrop/services/transfer_client.dart';
import 'package:pulsedrop/services/transfer_server.dart';
import 'package:pulsedrop/utils/formatters.dart';

void main() {
  group('Formatters & sanitization', () {
    test('formatBytes formats scales properly', () {
      expect(formatBytes(0), '0 B');
      expect(formatBytes(512), '512 B');
      expect(formatBytes(1024), '1.00 KB');
      expect(formatBytes(1024 * 1024 * 15), '15.0 MB');
    });

    test('sanitizeRelativePath blocks directory traversal', () {
      final safe = sanitizeRelativePath('../../Windows/System32/evil.exe');
      expect(safe.contains('..'), isFalse);
      expect(safe, p.join('Windows', 'System32', 'evil.exe'));
    });

    test('looksLikeUrl detects valid http/https links', () {
      expect(looksLikeUrl('https://flutter.dev'), isTrue);
      expect(looksLikeUrl('http://192.168.1.10:53317'), isTrue);
      expect(looksLikeUrl('just some plain text'), isFalse);
    });

    test('sanitizeFilename and normalizeIp handle Windows edge cases', () {
      expect(sanitizeFilename('CON.txt'), '_CON.txt');
      expect(sanitizeFilename('report. '), 'report');
      expect(normalizeIp('::ffff:192.168.1.42'), '192.168.1.42');
      expect(normalizeIp('192.168.1.42'), '192.168.1.42');
    });
  });

  group('TransferServer & TransferClient integration', () {
    test('transfers a file and text over localhost with PIN protection', () async {
      final tempDir = await Directory.systemTemp.createTemp('pulsedrop_test_');
      final receiveDir = Directory(p.join(tempDir.path, 'recv'));
      await receiveDir.create();
      final sourceFile = File(p.join(tempDir.path, 'hello.txt'));
      await sourceFile.writeAsString('Hello from PulseDrop test!');

      String? receivedText;
      HistoryEntry? lastHistory;

      final serverDevice = DeviceInfo(
        id: 'server-1',
        alias: 'Test Receiver',
        platform: 'windows',
        ip: '127.0.0.1',
        port: 0,
        requiresPin: true,
        lastSeen: DateTime.now(),
      );

      final server = TransferServer(
        selfProvider: () => serverDevice,
        saveDirProvider: () => receiveDir.path,
        pinEnabledProvider: () => true,
        pinCodeProvider: () => '246810',
        sharedFilesProvider: () => const [],
        isTrustedProvider: (_) => false,
        autoAcceptTrustedProvider: () => false,
        onApprovalRequest: (_) async => true,
        onPeerSeen: (_) {},
        onTransferUpdate: (_) {},
        onHistoryAdded: (h) => lastHistory = h,
        onTextReceived: (text, _) => receivedText = text,
      );

      final started = await server.start(0);
      expect(started, isTrue);
      final port = server.boundPort!;

      final target = serverDevice.copyWith(port: port);
      final sender = DeviceInfo(
        id: 'sender-1',
        alias: 'Test Phone',
        platform: 'android',
        ip: '127.0.0.1',
        port: 53317,
        lastSeen: DateTime.now(),
      );

      final client = TransferClient();

      // Wrong PIN must fail
      expect(
        () => client.sendText(
          self: sender,
          target: target,
          text: 'secret',
          pin: '000000',
        ),
        throwsException,
      );

      // Correct PIN succeeds
      final textOk = await client.sendText(
        self: sender,
        target: target,
        text: 'https://example.com',
        pin: '246810',
      );
      expect(textOk, isTrue);
      expect(receivedText, 'https://example.com');

      // File upload succeeds and contents match
      final staged = StagedFile(
        id: 'f1',
        name: 'hello.txt',
        path: sourceFile.path,
        relativePath: 'Docs/hello.txt',
        size: await sourceFile.length(),
        mimeType: 'text/plain',
      );

      await client.sendFiles(
        self: sender,
        target: target,
        files: [staged],
        pin: '246810',
        onProgress: (_) {},
        onHistory: (_) {},
      );

      final saved = File(p.join(receiveDir.path, 'Docs', 'hello.txt'));
      expect(await saved.exists(), isTrue);
      expect(await saved.readAsString(), 'Hello from PulseDrop test!');
      expect(lastHistory?.success, isTrue);

      await server.stop();
      await tempDir.delete(recursive: true);
    });

    test('POST /api/register performs two-way peer discovery', () async {
      DeviceInfo? discoveredByServer;
      final serverDevice = DeviceInfo(
        id: 'pc-1',
        alias: 'My PC',
        platform: 'windows',
        ip: '127.0.0.1',
        port: 0,
        lastSeen: DateTime.now(),
      );
      final phoneDevice = DeviceInfo(
        id: 'phone-1',
        alias: 'My Phone',
        platform: 'android',
        ip: '127.0.0.1',
        port: 53317,
        lastSeen: DateTime.now(),
      );

      final server = TransferServer(
        selfProvider: () => serverDevice,
        saveDirProvider: () => Directory.systemTemp.path,
        pinEnabledProvider: () => false,
        pinCodeProvider: () => '000000',
        sharedFilesProvider: () => const [],
        isTrustedProvider: (_) => false,
        autoAcceptTrustedProvider: () => false,
        onApprovalRequest: (_) async => true,
        onPeerSeen: (peer) => discoveredByServer = peer,
        onTransferUpdate: (_) {},
        onHistoryAdded: (_) {},
        onTextReceived: (_, _) {},
      );

      expect(await server.start(0), isTrue);
      final port = server.boundPort!;

      final client = DiscoveryService();
      await client.start(() => phoneDevice);
      final found = await client.probeByIp('127.0.0.1', port);

      expect(found?.id, 'pc-1');
      expect(found?.alias, 'My PC');
      expect(discoveredByServer?.id, 'phone-1');
      expect(discoveredByServer?.alias, 'My Phone');

      await client.stop();
      client.dispose();
      await server.stop();
    });
  });
}

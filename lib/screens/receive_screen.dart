import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../services/app_controller.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';
import '../widgets/radar_pulse.dart';
import '../widgets/transfer_tile.dart';

class ReceiveScreen extends StatelessWidget {
  const ReceiveScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final ctrl = context.watch<AppController>();
    final isWide = MediaQuery.sizeOf(context).width >= 900;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final identityCard = Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            RadarPulse(
              size: 136,
              active: ctrl.serverRunning,
              color: ctrl.serverRunning ? AppColors.emerald : AppColors.amber,
              child: Container(
                width: 68,
                height: 68,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    colors: ctrl.serverRunning
                        ? [AppColors.indigo, AppColors.cyan]
                        : [Colors.grey.shade700, Colors.grey.shade600],
                  ),
                  boxShadow: [
                    if (ctrl.serverRunning)
                      BoxShadow(
                        color: AppColors.cyan.withValues(alpha: 0.3),
                        blurRadius: 24,
                      ),
                  ],
                ),
                child: Icon(
                  platformIcon(ctrl.selfDevice.platform),
                  color: Colors.white,
                  size: 30,
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              ctrl.settings.alias,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              decoration: BoxDecoration(
                color: (ctrl.serverRunning ? AppColors.emerald : AppColors.rose)
                    .withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(99),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: ctrl.serverRunning ? AppColors.emerald : AppColors.rose,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    ctrl.serverRunning
                        ? 'Visible on local network'
                        : 'Receiver paused',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: ctrl.serverRunning ? AppColors.emerald : AppColors.rose,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: isDark ? AppColors.darkBg : AppColors.lightBg,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                children: [
                  _infoRow(context, 'Local Address', ctrl.portalUrl, copyable: true),
                  const Divider(height: 18),
                  _infoRow(
                    context,
                    'Save Folder',
                    ctrl.settings.saveDir,
                    copyable: false,
                  ),
                  const Divider(height: 18),
                  _infoRow(
                    context,
                    'PIN Security',
                    ctrl.settings.pinEnabled
                        ? 'Active (${ctrl.settings.pinCode})'
                        : 'Off (approval dialog enabled)',
                    copyable: false,
                    accent: ctrl.settings.pinEnabled
                        ? AppColors.amber
                        : AppColors.emerald,
                  ),
                ],
              ),
            ),
            if (!ctrl.serverRunning && ctrl.server.lastStartError != null) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.rose.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  'Server error: ${ctrl.server.lastStartError}',
                  style: const TextStyle(color: AppColors.rose, fontSize: 12),
                ),
              ),
            ],
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: ctrl.toggleServer,
                style: FilledButton.styleFrom(
                  backgroundColor: ctrl.serverRunning
                      ? AppColors.rose.withValues(alpha: 0.16)
                      : AppColors.emerald,
                  foregroundColor:
                      ctrl.serverRunning ? AppColors.rose : Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                icon: Icon(
                  ctrl.serverRunning
                      ? Icons.pause_circle_rounded
                      : Icons.play_circle_rounded,
                ),
                label: Text(
                  ctrl.serverRunning ? 'Pause Receiving' : 'Start Receiving',
                ),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: ctrl.openSaveFolder,
                    icon: const Icon(Icons.folder_open_rounded, size: 17),
                    label: const Text('Open Folder'),
                  ),
                ),
                if (Platform.isWindows) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: ctrl.allowInWindowsFirewall,
                      icon: const Icon(Icons.shield_rounded, size: 17),
                      label: const Text('Allow Firewall'),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );

    final qrCard = Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Text(
              'Quick Drop QR',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 4),
            Text(
              'Scan from any phone camera — even without installing the app',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 18),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                boxShadow: [
                  BoxShadow(
                    color: AppColors.indigo.withValues(alpha: 0.18),
                    blurRadius: 24,
                  ),
                ],
              ),
              child: QrImageView(
                data: ctrl.portalUrl,
                version: QrVersions.auto,
                size: 190,
                backgroundColor: Colors.white,
              ),
            ),
            const SizedBox(height: 14),
            SelectableText(
              ctrl.portalUrl,
              style: const TextStyle(
                color: AppColors.cyan,
                fontWeight: FontWeight.w700,
                fontSize: 14,
              ),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: ctrl.portalUrl));
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Web Drop link copied')),
                );
              },
              icon: const Icon(Icons.copy_rounded, size: 17),
              label: const Text('Copy Link'),
            ),
          ],
        ),
      ),
    );

    return SingleChildScrollView(
      padding: EdgeInsets.all(isWide ? 28 : 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Receive', style: Theme.of(context).textTheme.headlineMedium),
          const SizedBox(height: 4),
          Text(
            'Your device is ready to accept files and text over Wi-Fi',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(fontSize: 13.5),
          ),
          const SizedBox(height: 22),
          if (isWide)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: identityCard),
                const SizedBox(width: 22),
                Expanded(child: qrCard),
              ],
            )
          else ...[
            identityCard,
            const SizedBox(height: 16),
            qrCard,
          ],
          if (ctrl.activeTransfers.isNotEmpty) ...[
            const SizedBox(height: 24),
            Text(
              'Active Transfers',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 10),
            ...ctrl.activeTransfers.take(6).map(
                  (t) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: TransferTile(
                      transfer: t,
                      onCancel: () => ctrl.cancelTransferSession(t.sessionId),
                    ),
                  ),
                ),
          ],
          const SizedBox(height: 80),
        ],
      ),
    );
  }

  Widget _infoRow(
    BuildContext context,
    String label,
    String value, {
    required bool copyable,
    Color? accent,
  }) {
    return Row(
      children: [
        Text(label, style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.right,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontWeight: FontWeight.w600,
              fontSize: 13,
              color: accent,
            ),
          ),
        ),
        if (copyable) ...[
          const SizedBox(width: 4),
          InkWell(
            onTap: () {
              Clipboard.setData(ClipboardData(text: value));
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Address copied')),
              );
            },
            child: const Icon(Icons.copy_rounded, size: 15, color: AppColors.cyan),
          ),
        ],
      ],
    );
  }
}

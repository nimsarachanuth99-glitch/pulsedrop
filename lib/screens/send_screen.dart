import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/models.dart';
import '../services/app_controller.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';
import '../widgets/device_card.dart';
import '../widgets/dialogs.dart';
import '../widgets/qr_scanner_screen.dart';
import '../widgets/radar_pulse.dart';
import '../widgets/transfer_tile.dart';

class SendScreen extends StatelessWidget {
  final bool isDraggingOver;
  const SendScreen({super.key, this.isDraggingOver = false});

  Future<void> _sendFilesFlow(
    BuildContext context,
    AppController ctrl,
    DeviceInfo device,
  ) async {
    if (ctrl.stagedFiles.isEmpty) {
      await ctrl.pickFiles();
      if (ctrl.stagedFiles.isEmpty) return;
    }
    String? pin;
    if (device.requiresPin && !ctrl.settings.isTrusted(device.id)) {
      if (!context.mounted) return;
      pin = await showPinPromptDialog(context, deviceName: device.alias);
      if (pin == null || pin.isEmpty) return;
    }
    await ctrl.sendStagedTo(device, pin: pin);
  }

  Future<void> _sendTextFlow(
    BuildContext context,
    AppController ctrl,
    DeviceInfo device,
  ) async {
    final text = await showSendTextDialog(context, deviceName: device.alias);
    if (text == null || text.isEmpty) return;
    String? pin;
    if (device.requiresPin && !ctrl.settings.isTrusted(device.id)) {
      if (!context.mounted) return;
      pin = await showPinPromptDialog(context, deviceName: device.alias);
      if (pin == null || pin.isEmpty) return;
    }
    await ctrl.sendTextTo(device, text, pin: pin);
  }

  Future<void> _scanQr(BuildContext context, AppController ctrl) async {
    final result = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const QrScannerScreen()),
    );
    if (result != null && result.trim().isNotEmpty) {
      await ctrl.addDeviceByIp(result.trim());
    }
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = context.watch<AppController>();
    final isWide = MediaQuery.sizeOf(context).width >= 900;

    return SingleChildScrollView(
      padding: EdgeInsets.all(isWide ? 28 : 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Send',
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Share files, folders, and text instantly over Wi-Fi',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(fontSize: 13.5),
                    ),
                  ],
                ),
              ),
              if (Platform.isAndroid || Platform.isIOS)
                IconButton.filledTonal(
                  tooltip: 'Scan QR',
                  onPressed: () => _scanQr(context, ctrl),
                  icon: const Icon(Icons.qr_code_scanner_rounded),
                ),
              const SizedBox(width: 8),
              IconButton.filledTonal(
                tooltip: 'Add by IP',
                onPressed: () async {
                  final ip = await showManualIpDialog(context);
                  if (ip != null && ip.isNotEmpty) {
                    await ctrl.addDeviceByIp(ip);
                  }
                },
                icon: const Icon(Icons.add_link_rounded),
              ),
              const SizedBox(width: 8),
              FilledButton.tonalIcon(
                onPressed: ctrl.scanNow,
                icon: ctrl.isScanning
                    ? const SizedBox(
                        width: 15,
                        height: 15,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.radar_rounded, size: 18),
                label: const Text('Scan'),
              ),
            ],
          ),
          const SizedBox(height: 22),

          if (isWide)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 5, child: _buildSelectionPanel(context, ctrl)),
                const SizedBox(width: 22),
                Expanded(flex: 6, child: _buildDevicesPanel(context, ctrl)),
              ],
            )
          else ...[
            _buildSelectionPanel(context, ctrl),
            const SizedBox(height: 20),
            _buildDevicesPanel(context, ctrl),
          ],

          if (ctrl.activeTransfers.isNotEmpty) ...[
            const SizedBox(height: 24),
            Row(
              children: [
                Text(
                  'Live Transfers',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const Spacer(),
                TextButton(
                  onPressed: ctrl.clearCompletedTransfers,
                  child: const Text('Clear finished'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            ...ctrl.activeTransfers.take(8).map(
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

  Widget _buildSelectionPanel(BuildContext context, AppController ctrl) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        color: isDraggingOver
            ? AppColors.indigo.withValues(alpha: 0.14)
            : (isDark ? AppColors.darkCard : AppColors.lightCard),
        border: Border.all(
          color: isDraggingOver
              ? AppColors.cyan
              : (isDark ? AppColors.darkBorder : AppColors.lightBorder),
          width: isDraggingOver ? 2 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [AppColors.indigo, AppColors.violet],
                  ),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(
                  Icons.cloud_upload_rounded,
                  color: Colors.white,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      ctrl.stagedFiles.isEmpty
                          ? 'Ready to drop'
                          : '${ctrl.stagedFiles.length} file${ctrl.stagedFiles.length == 1 ? '' : 's'} selected',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    Text(
                      ctrl.stagedFiles.isEmpty
                          ? 'Drag & drop files here or pick below'
                          : formatBytes(ctrl.totalStagedBytes),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              if (ctrl.stagedFiles.isNotEmpty)
                TextButton.icon(
                  onPressed: ctrl.clearStagedFiles,
                  icon: const Icon(Icons.delete_outline_rounded, size: 17),
                  label: const Text('Clear'),
                ),
            ],
          ),
          const SizedBox(height: 16),

          // Quick action chips
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              FilledButton.icon(
                onPressed: ctrl.pickFiles,
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.indigo,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                icon: const Icon(Icons.insert_drive_file_rounded, size: 18),
                label: const Text('Files'),
              ),
              FilledButton.tonalIcon(
                onPressed: ctrl.pickFolder,
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                icon: const Icon(Icons.folder_rounded, size: 18),
                label: const Text('Folder'),
              ),
              OutlinedButton.icon(
                onPressed: () => showQrShareDialog(
                  context,
                  alias: ctrl.settings.alias,
                  url: ctrl.portalUrl,
                  pinEnabled: ctrl.settings.pinEnabled,
                  pinCode: ctrl.settings.pinCode,
                  stagedFileCount: ctrl.stagedFiles.length,
                ),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                icon: const Icon(Icons.qr_code_2_rounded, size: 18),
                label: const Text('QR Share'),
              ),
            ],
          ),

          if (ctrl.stagedFiles.isNotEmpty) ...[
            const SizedBox(height: 16),
            const Divider(height: 1),
            const SizedBox(height: 12),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 240),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: ctrl.stagedFiles.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (ctx, i) {
                  final f = ctrl.stagedFiles[i];
                  final color = fileTypeColor(f.name);
                  return Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: isDark ? AppColors.darkBg : AppColors.lightBg,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: color.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(fileTypeIcon(f.name), color: color, size: 18),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                f.relativePath,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13.5,
                                ),
                              ),
                              Text(
                                formatBytes(f.size),
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          onPressed: () => ctrl.removeStagedFile(f.id),
                          icon: const Icon(Icons.close_rounded, size: 18),
                          visualDensity: VisualDensity.compact,
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildDevicesPanel(BuildContext context, AppController ctrl) {
    final devices = ctrl.nearbyDevices;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              'Nearby Devices',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(width: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
              decoration: BoxDecoration(
                color: devices.isNotEmpty
                    ? AppColors.emerald.withValues(alpha: 0.15)
                    : AppColors.indigo.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(99),
              ),
              child: Text(
                '${devices.length} online',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: devices.isNotEmpty ? AppColors.emerald : AppColors.indigo,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (devices.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 34, horizontal: 20),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              color: isDark ? AppColors.darkCard : AppColors.lightCard,
              border: Border.all(
                color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
              ),
            ),
            child: Column(
              children: [
                RadarPulse(
                  size: 110,
                  active: ctrl.serverRunning,
                  color: AppColors.cyan,
                  child: Container(
                    width: 52,
                    height: 52,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        colors: [AppColors.indigo, AppColors.cyan],
                      ),
                    ),
                    child: const Icon(
                      Icons.wifi_tethering_rounded,
                      color: Colors.white,
                      size: 26,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Looking for nearby devices...',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 6),
                Text(
                  'Make sure both your PC and phone are on the same Wi-Fi or hotspot.\nOr tap "QR Share" to transfer via browser instantly.',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          )
        else
          ...devices.map(
            (device) => Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: DeviceCard(
                device: device,
                hasStagedFiles: ctrl.stagedFiles.isNotEmpty,
                isTrusted: ctrl.settings.isTrusted(device.id),
                onSendFiles: () => _sendFilesFlow(context, ctrl, device),
                onSendText: () => _sendTextFlow(context, ctrl, device),
              ),
            ),
          ),
      ],
    );
  }
}

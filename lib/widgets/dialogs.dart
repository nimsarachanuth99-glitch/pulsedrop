import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../models/models.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';

Future<void> showIncomingOfferDialog({
  required BuildContext context,
  required PendingOffer offer,
  required Future<void> Function(bool accept, bool trust) onDecision,
}) async {
  var trustSender = false;
  var dialogOpen = true;
  offer.decision.future.whenComplete(() {
    if (dialogOpen && context.mounted) {
      dialogOpen = false;
      final nav = Navigator.of(context, rootNavigator: true);
      if (nav.canPop()) nav.pop();
    }
  });
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final canTrust = offer.sender.platform != 'web';
        return AlertDialog(
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.cyan.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  platformIcon(offer.sender.platform),
                  color: AppColors.cyan,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Incoming Transfer',
                      style: Theme.of(ctx).textTheme.titleLarge,
                    ),
                    Text(
                      '${offer.sender.alias} (${offer.sender.ip})',
                      style: Theme.of(ctx).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${offer.files.length} file${offer.files.length == 1 ? '' : 's'} • ${formatBytes(offer.totalBytes)}',
                  style: Theme.of(ctx).textTheme.titleMedium,
                ),
                const SizedBox(height: 10),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 200),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: offer.files.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 6),
                    itemBuilder: (_, i) {
                      final f = offer.files[i];
                      return Row(
                        children: [
                          Icon(
                            fileTypeIcon(f.name),
                            size: 18,
                            color: fileTypeColor(f.name),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              f.relativePath,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(ctx).textTheme.bodyMedium,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            formatBytes(f.size),
                            style: Theme.of(ctx).textTheme.bodySmall,
                          ),
                        ],
                      );
                    },
                  ),
                ),
                if (canTrust) ...[
                  const SizedBox(height: 12),
                  CheckboxListTile(
                    value: trustSender,
                    onChanged: (v) => setState(() => trustSender = v ?? false),
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    title: const Text(
                      'Trust this device for future transfers',
                      style: TextStyle(fontSize: 13),
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () async {
                dialogOpen = false;
                Navigator.of(ctx).pop();
                await onDecision(false, false);
              },
              child: const Text('Decline', style: TextStyle(color: AppColors.rose)),
            ),
            FilledButton.icon(
              onPressed: () async {
                dialogOpen = false;
                Navigator.of(ctx).pop();
                await onDecision(true, trustSender);
              },
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.emerald,
                foregroundColor: Colors.white,
              ),
              icon: const Icon(Icons.download_rounded, size: 18),
              label: const Text('Accept'),
            ),
          ],
        );
      },
    ),
  );
  dialogOpen = false;
}

Future<String?> showPinPromptDialog(
  BuildContext context, {
  required String deviceName,
}) {
  final controller = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Row(
        children: [
          const Icon(Icons.lock_rounded, color: AppColors.amber),
          const SizedBox(width: 10),
          Expanded(child: Text('Enter PIN for $deviceName')),
        ],
      ),
      content: TextField(
        controller: controller,
        autofocus: true,
        keyboardType: TextInputType.number,
        maxLength: 6,
        obscureText: true,
        decoration: const InputDecoration(
          hintText: '6-digit PIN',
          counterText: '',
        ),
        onSubmitted: (val) => Navigator.of(ctx).pop(val.trim()),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
          child: const Text('Continue'),
        ),
      ],
    ),
  );
}

Future<String?> showSendTextDialog(
  BuildContext context, {
  required String deviceName,
}) async {
  final controller = TextEditingController();
  final clip = await Clipboard.getData(Clipboard.kTextPlain);
  if (clip?.text != null && clip!.text!.trim().isNotEmpty) {
    controller.text = clip.text!.trim();
  }
  if (!context.mounted) return null;

  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('Send text to $deviceName'),
      content: SizedBox(
        width: 380,
        child: TextField(
          controller: controller,
          maxLines: 5,
          minLines: 3,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'Type or paste text / link here...',
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton.icon(
          onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
          icon: const Icon(Icons.send_rounded, size: 17),
          label: const Text('Send'),
        ),
      ],
    ),
  );
}

Future<String?> showManualIpDialog(BuildContext context) {
  final controller = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Connect by IP Address'),
      content: SizedBox(
        width: 340,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Enter the IP shown on the other device (for example 192.168.1.42 or 192.168.1.42:53317).',
              style: Theme.of(ctx).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              autofocus: true,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(
                hintText: '192.168.1.42',
                prefixIcon: Icon(Icons.wifi_tethering_rounded),
              ),
              onSubmitted: (val) => Navigator.of(ctx).pop(val.trim()),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
          child: const Text('Connect'),
        ),
      ],
    ),
  );
}

Future<void> showQrShareDialog(
  BuildContext context, {
  required String alias,
  required String url,
  required bool pinEnabled,
  required String pinCode,
  required int stagedFileCount,
}) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Quick Connect QR'),
      content: SizedBox(
        width: 300,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
              ),
              child: QrImageView(
                data: url,
                version: QrVersions.auto,
                size: 200,
                backgroundColor: Colors.white,
              ),
            ),
            const SizedBox(height: 14),
            Text(alias, style: Theme.of(ctx).textTheme.titleMedium),
            const SizedBox(height: 4),
            SelectableText(
              url,
              style: const TextStyle(
                color: AppColors.cyan,
                fontWeight: FontWeight.w600,
                fontSize: 13,
              ),
            ),
            if (stagedFileCount > 0) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: AppColors.indigo.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  '$stagedFileCount file${stagedFileCount == 1 ? '' : 's'} ready to download',
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.indigo,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
            if (pinEnabled) ...[
              const SizedBox(height: 8),
              Text(
                'PIN: $pinCode',
                style: const TextStyle(
                  color: AppColors.amber,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 2,
                ),
              ),
            ],
            const SizedBox(height: 8),
            Text(
              'Scan with PulseDrop or any phone camera to send & receive files over Wi-Fi.',
              textAlign: TextAlign.center,
              style: Theme.of(ctx).textTheme.bodySmall,
            ),
          ],
        ),
      ),
      actions: [
        TextButton.icon(
          onPressed: () {
            Clipboard.setData(ClipboardData(text: url));
            ScaffoldMessenger.of(ctx).showSnackBar(
              const SnackBar(content: Text('Link copied to clipboard')),
            );
          },
          icon: const Icon(Icons.copy_rounded, size: 17),
          label: const Text('Copy URL'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Done'),
        ),
      ],
    ),
  );
}

Future<void> showReceivedTextDialog(
  BuildContext context, {
  required String text,
  required DeviceInfo sender,
}) {
  final isLink = looksLikeUrl(text);
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Row(
        children: [
          Icon(
            isLink ? Icons.link_rounded : Icons.chat_bubble_rounded,
            color: AppColors.cyan,
          ),
          const SizedBox(width: 10),
          Expanded(child: Text('From ${sender.alias}')),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 240, maxWidth: 380),
        child: SingleChildScrollView(
          child: SelectableText(
            text,
            style: Theme.of(ctx).textTheme.bodyMedium,
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Close'),
        ),
        FilledButton.icon(
          onPressed: () {
            Clipboard.setData(ClipboardData(text: text));
            Navigator.of(ctx).pop();
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Copied to clipboard')),
            );
          },
          icon: const Icon(Icons.copy_rounded, size: 17),
          label: const Text('Copy'),
        ),
      ],
    ),
  );
}

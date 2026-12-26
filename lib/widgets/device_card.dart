import 'package:flutter/material.dart';

import '../models/models.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';

class DeviceCard extends StatelessWidget {
  final DeviceInfo device;
  final bool hasStagedFiles;
  final bool isTrusted;
  final VoidCallback onSendFiles;
  final VoidCallback onSendText;

  const DeviceCard({
    super.key,
    required this.device,
    required this.hasStagedFiles,
    required this.isTrusted,
    required this.onSendFiles,
    required this.onSendText,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = device.isDesktop ? AppColors.indigo : AppColors.cyan;

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        color: isDark ? AppColors.darkCard : AppColors.lightCard,
        border: Border.all(
          color: isDark
              ? (hasStagedFiles ? accent.withValues(alpha: 0.45) : AppColors.darkBorder)
              : (hasStagedFiles ? accent.withValues(alpha: 0.45) : AppColors.lightBorder),
        ),
        boxShadow: isDark
            ? [
                if (hasStagedFiles)
                  BoxShadow(
                    color: accent.withValues(alpha: 0.14),
                    blurRadius: 18,
                    offset: const Offset(0, 6),
                  ),
              ]
            : [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.04),
                  blurRadius: 14,
                  offset: const Offset(0, 4),
                ),
              ],
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: hasStagedFiles ? onSendFiles : onSendText,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Stack(
                children: [
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          accent.withValues(alpha: 0.24),
                          accent.withValues(alpha: 0.08),
                        ],
                      ),
                      border: Border.all(color: accent.withValues(alpha: 0.3)),
                    ),
                    child: Icon(
                      platformIcon(device.platform),
                      color: accent,
                      size: 26,
                    ),
                  ),
                  Positioned(
                    right: 0,
                    bottom: 0,
                    child: Container(
                      width: 13,
                      height: 13,
                      decoration: BoxDecoration(
                        color: AppColors.emerald,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: isDark ? AppColors.darkCard : AppColors.lightCard,
                          width: 2,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            device.alias,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                        if (isTrusted) ...[
                          const SizedBox(width: 6),
                          Tooltip(
                            message: 'Trusted device',
                            child: Icon(
                              Icons.verified_rounded,
                              size: 16,
                              color: AppColors.emerald,
                            ),
                          ),
                        ],
                        if (device.requiresPin) ...[
                          const SizedBox(width: 6),
                          Tooltip(
                            message: 'PIN protected',
                            child: Icon(
                              Icons.lock_rounded,
                              size: 15,
                              color: AppColors.amber,
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${device.platform.toUpperCase()} • ${device.ip}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filledTonal(
                tooltip: 'Send text or link',
                onPressed: onSendText,
                style: IconButton.styleFrom(
                  backgroundColor: accent.withValues(alpha: 0.12),
                  foregroundColor: accent,
                ),
                icon: const Icon(Icons.chat_bubble_outline_rounded, size: 19),
              ),
              const SizedBox(width: 6),
              FilledButton.icon(
                onPressed: onSendFiles,
                style: FilledButton.styleFrom(
                  backgroundColor: accent,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: const Icon(Icons.send_rounded, size: 16),
                label: Text(hasStagedFiles ? 'Send' : 'Drop'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

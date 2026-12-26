import 'package:flutter/material.dart';

import '../models/models.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';

class TransferTile extends StatelessWidget {
  final ActiveTransfer transfer;
  final VoidCallback? onCancel;

  const TransferTile({
    super.key,
    required this.transfer,
    this.onCancel,
  });

  @override
  Widget build(BuildContext context) {
    final isSend = transfer.direction == TransferDirection.send;
    final isActive = transfer.status == TransferStatus.transferring ||
        transfer.status == TransferStatus.queued;

    Color statusColor;
    String statusLabel;
    switch (transfer.status) {
      case TransferStatus.completed:
        statusColor = AppColors.emerald;
        statusLabel = 'Completed';
        break;
      case TransferStatus.failed:
        statusColor = AppColors.rose;
        statusLabel = 'Failed';
        break;
      case TransferStatus.cancelled:
      case TransferStatus.declined:
        statusColor = AppColors.amber;
        statusLabel = transfer.status == TransferStatus.cancelled
            ? 'Cancelled'
            : 'Declined';
        break;
      case TransferStatus.waitingApproval:
        statusColor = AppColors.amber;
        statusLabel = 'Waiting approval...';
        break;
      case TransferStatus.queued:
        statusColor = AppColors.cyan;
        statusLabel = 'Queued';
        break;
      case TransferStatus.transferring:
        statusColor = isSend ? AppColors.indigo : AppColors.cyan;
        statusLabel =
            '${(transfer.progress * 100).toStringAsFixed(0)}% • ${formatSpeed(transfer.speedBytesPerSec)} • ${formatEta(transfer.etaSeconds)}';
        break;
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: fileTypeColor(transfer.name).withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Icon(
                    fileTypeIcon(transfer.name),
                    size: 20,
                    color: fileTypeColor(transfer.name),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        transfer.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(fontSize: 14),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${isSend ? 'To' : 'From'} ${transfer.peerName} • ${formatBytes(transfer.bytesTransferred)} / ${formatBytes(transfer.totalBytes)}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                if (isActive && onCancel != null)
                  IconButton(
                    tooltip: 'Cancel',
                    onPressed: onCancel,
                    icon: const Icon(Icons.close_rounded, size: 18),
                  )
                else
                  Icon(
                    transfer.status == TransferStatus.completed
                        ? Icons.check_circle_rounded
                        : transfer.status == TransferStatus.failed
                            ? Icons.error_rounded
                            : Icons.cancel_rounded,
                    color: statusColor,
                    size: 20,
                  ),
              ],
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: LinearProgressIndicator(
                minHeight: 6,
                value: isActive && transfer.totalBytes == 0
                    ? null
                    : transfer.progress,
                backgroundColor: statusColor.withValues(alpha: 0.14),
                valueColor: AlwaysStoppedAnimation<Color>(statusColor),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              transfer.error != null && transfer.status == TransferStatus.failed
                  ? '$statusLabel: ${transfer.error}'
                  : statusLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: statusColor,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

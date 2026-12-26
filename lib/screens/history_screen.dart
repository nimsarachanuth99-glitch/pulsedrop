import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../models/models.dart';
import '../services/app_controller.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  int _filter = 0; // 0 = All, 1 = Received, 2 = Sent

  @override
  Widget build(BuildContext context) {
    final ctrl = context.watch<AppController>();
    final isWide = MediaQuery.sizeOf(context).width >= 900;

    final entries = ctrl.settings.history.where((h) {
      if (_filter == 1) return h.direction == TransferDirection.receive;
      if (_filter == 2) return h.direction == TransferDirection.send;
      return true;
    }).toList();

    return SingleChildScrollView(
      padding: EdgeInsets.all(isWide ? 28 : 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('History', style: Theme.of(context).textTheme.headlineMedium),
                    const SizedBox(height: 4),
                    Text(
                      '${ctrl.settings.history.length} total transfer${ctrl.settings.history.length == 1 ? '' : 's'}',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(fontSize: 13.5),
                    ),
                  ],
                ),
              ),
              if (ctrl.settings.history.isNotEmpty)
                TextButton.icon(
                  onPressed: () async {
                    final confirm = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: const Text('Clear history?'),
                        content: const Text(
                          'This removes transfer logs from PulseDrop. Your saved files stay untouched.',
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.of(ctx).pop(false),
                            child: const Text('Cancel'),
                          ),
                          FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: AppColors.rose,
                            ),
                            onPressed: () => Navigator.of(ctx).pop(true),
                            child: const Text('Clear'),
                          ),
                        ],
                      ),
                    );
                    if (confirm == true) await ctrl.clearHistory();
                  },
                  icon: const Icon(Icons.delete_sweep_rounded, size: 18),
                  label: const Text('Clear all'),
                ),
            ],
          ),
          const SizedBox(height: 16),
          SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 0, label: Text('All')),
              ButtonSegment(value: 1, label: Text('Received')),
              ButtonSegment(value: 2, label: Text('Sent')),
            ],
            selected: {_filter},
            onSelectionChanged: (sel) => setState(() => _filter = sel.first),
          ),
          const SizedBox(height: 18),
          if (entries.isEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 56, horizontal: 20),
                child: Center(
                  child: Column(
                    children: [
                      Icon(
                        Icons.history_rounded,
                        size: 52,
                        color: AppColors.indigo.withValues(alpha: 0.55),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'No transfers yet',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Files, folders, and text you share will show up here.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ),
            )
          else
            ...entries.map(
              (entry) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _HistoryCard(
                  entry: entry,
                  onDelete: () => ctrl.removeHistoryEntry(entry.id),
                ),
              ),
            ),
          const SizedBox(height: 80),
        ],
      ),
    );
  }
}

class _HistoryCard extends StatelessWidget {
  final HistoryEntry entry;
  final VoidCallback onDelete;

  const _HistoryCard({required this.entry, required this.onDelete});

  @override
  Widget build(BuildContext context) {
    final isSend = entry.direction == TransferDirection.send;
    final isText = entry.kind == EntryKind.text;
    final color = isText
        ? AppColors.cyan
        : entry.success
            ? fileTypeColor(entry.title)
            : AppColors.rose;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(13),
              ),
              child: Icon(
                isText
                    ? (looksLikeUrl(entry.textContent ?? '')
                        ? Icons.link_rounded
                        : Icons.chat_bubble_outline_rounded)
                    : fileTypeIcon(entry.title),
                color: color,
                size: 22,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(fontSize: 14.5),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Icon(
                        isSend ? Icons.north_east_rounded : Icons.south_west_rounded,
                        size: 13,
                        color: isSend ? AppColors.indigo : AppColors.emerald,
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          '${isSend ? 'To' : 'From'} ${entry.peerName} • ${isText ? 'Text' : formatBytes(entry.size)} • ${formatTimestamp(entry.timestamp)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                    ],
                  ),
                  if (!entry.success && entry.error != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      entry.error!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11.5, color: AppColors.rose),
                    ),
                  ],
                ],
              ),
            ),
            if (isText && entry.textContent != null)
              IconButton(
                tooltip: 'Copy text',
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: entry.textContent!));
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Copied to clipboard')),
                  );
                },
                icon: const Icon(Icons.copy_rounded, size: 18),
              )
            else if (entry.localPath != null)
              IconButton(
                tooltip: 'Copy path',
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: entry.localPath!));
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('File path copied')),
                  );
                },
                icon: const Icon(Icons.folder_open_rounded, size: 18),
              ),
            IconButton(
              tooltip: 'Remove',
              onPressed: onDelete,
              icon: const Icon(Icons.close_rounded, size: 18),
            ),
          ],
        ),
      ),
    );
  }
}

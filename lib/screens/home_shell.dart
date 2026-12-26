import 'dart:async';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/models.dart';
import '../services/app_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/dialogs.dart';
import 'history_screen.dart';
import 'receive_screen.dart';
import 'send_screen.dart';
import 'settings_screen.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _selectedIndex = 0;
  bool _isDragging = false;
  final Set<String> _shownOffers = {};
  StreamSubscription<String>? _toastSub;
  StreamSubscription<Map<String, dynamic>>? _textSub;

  @override
  void initState() {
    super.initState();
    final ctrl = context.read<AppController>();
    _toastSub = ctrl.toastStream.listen((msg) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(msg)));
    });
    _textSub = ctrl.textEventStream.listen((event) {
      if (!mounted) return;
      showReceivedTextDialog(
        context,
        text: event['text'] as String,
        sender: event['sender'] as DeviceInfo,
      );
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final ctrl = context.watch<AppController>();
    for (final offer in ctrl.pendingOffers) {
      if (_shownOffers.add(offer.sessionId)) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          showIncomingOfferDialog(
            context: context,
            offer: offer,
            onDecision: (accept, trust) => ctrl.decideOffer(
              offer,
              accept: accept,
              trustSender: trust,
            ),
          ).whenComplete(() => _shownOffers.remove(offer.sessionId));
        });
      }
    }
  }

  @override
  void dispose() {
    _toastSub?.cancel();
    _textSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = context.watch<AppController>();
    final width = MediaQuery.sizeOf(context).width;
    final isDesktopLayout = width >= 820;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final screens = [
      SendScreen(isDraggingOver: _isDragging),
      const ReceiveScreen(),
      const HistoryScreen(),
      const SettingsScreen(),
    ];

    final content = DropTarget(
      onDragEntered: (_) => setState(() => _isDragging = true),
      onDragExited: (_) => setState(() => _isDragging = false),
      onDragDone: (details) async {
        setState(() => _isDragging = false);
        final paths = details.files.map((x) => x.path).toList();
        await ctrl.addPaths(paths);
        if (_selectedIndex != 0 && mounted) {
          setState(() => _selectedIndex = 0);
        }
      },
      child: Stack(
        children: [
          IndexedStack(
            index: _selectedIndex,
            children: screens,
          ),
          if (_isDragging)
            Positioned.fill(
              child: IgnorePointer(
                child: Container(
                  margin: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppColors.indigo.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(28),
                    border: Border.all(color: AppColors.cyan, width: 3),
                  ),
                  child: const Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.cloud_upload_rounded,
                          size: 64,
                          color: AppColors.cyan,
                        ),
                        SizedBox(height: 12),
                        Text(
                          'Drop files or folders to stage',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );

    if (isDesktopLayout) {
      return Scaffold(
        body: Row(
          children: [
            Container(
              width: 236,
              decoration: BoxDecoration(
                color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
                border: Border(
                  right: BorderSide(
                    color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
                  ),
                ),
              ),
              child: SafeArea(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 22, 20, 24),
                      child: Row(
                        children: [
                          Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(13),
                              gradient: const LinearGradient(
                                colors: [AppColors.indigo, AppColors.cyan],
                              ),
                            ),
                            child: const Icon(
                              Icons.bolt_rounded,
                              color: Colors.white,
                              size: 24,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'PulseDrop',
                                  style: Theme.of(context)
                                      .textTheme
                                      .titleLarge
                                      ?.copyWith(letterSpacing: -0.4),
                                ),
                                Text(
                                  ctrl.serverRunning ? 'Online' : 'Paused',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: ctrl.serverRunning
                                        ? AppColors.emerald
                                        : AppColors.rose,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    _SideNavItem(
                      icon: Icons.send_rounded,
                      label: 'Send',
                      selected: _selectedIndex == 0,
                      badge: ctrl.stagedFiles.isNotEmpty
                          ? ctrl.stagedFiles.length
                          : null,
                      onTap: () => setState(() => _selectedIndex = 0),
                    ),
                    _SideNavItem(
                      icon: Icons.download_rounded,
                      label: 'Receive',
                      selected: _selectedIndex == 1,
                      onTap: () => setState(() => _selectedIndex = 1),
                    ),
                    _SideNavItem(
                      icon: Icons.history_rounded,
                      label: 'History',
                      selected: _selectedIndex == 2,
                      onTap: () => setState(() => _selectedIndex = 2),
                    ),
                    _SideNavItem(
                      icon: Icons.settings_rounded,
                      label: 'Settings',
                      selected: _selectedIndex == 3,
                      onTap: () => setState(() => _selectedIndex = 3),
                    ),
                    const Spacer(),
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(14),
                          color: isDark ? AppColors.darkCard : AppColors.lightBg,
                          border: Border.all(
                            color: isDark
                                ? AppColors.darkBorder
                                : AppColors.lightBorder,
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              ctrl.settings.pinEnabled
                                  ? Icons.lock_rounded
                                  : Icons.shield_outlined,
                              size: 18,
                              color: ctrl.settings.pinEnabled
                                  ? AppColors.amber
                                  : AppColors.emerald,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    ctrl.settings.alias,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    ctrl.localIp,
                                    style: Theme.of(context).textTheme.bodySmall,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Expanded(child: SafeArea(child: content)),
          ],
        ),
      );
    }

    return Scaffold(
      body: SafeArea(child: content),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        onDestinationSelected: (i) => setState(() => _selectedIndex = i),
        backgroundColor: isDark ? AppColors.darkSurface : AppColors.lightSurface,
        destinations: [
          NavigationDestination(
            icon: Badge(
              isLabelVisible: ctrl.stagedFiles.isNotEmpty,
              label: Text('${ctrl.stagedFiles.length}'),
              child: const Icon(Icons.send_rounded),
            ),
            label: 'Send',
          ),
          const NavigationDestination(
            icon: Icon(Icons.download_rounded),
            label: 'Receive',
          ),
          const NavigationDestination(
            icon: Icon(Icons.history_rounded),
            label: 'History',
          ),
          const NavigationDestination(
            icon: Icon(Icons.settings_rounded),
            label: 'Settings',
          ),
        ],
      ),
    );
  }
}

class _SideNavItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final int? badge;
  final VoidCallback onTap;

  const _SideNavItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.badge,
  });

  @override
  Widget build(BuildContext context) {
    final color = selected
        ? AppColors.indigo
        : Theme.of(context).textTheme.bodySmall?.color;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            color: selected
                ? AppColors.indigo.withValues(alpha: 0.14)
                : Colors.transparent,
          ),
          child: Row(
            children: [
              Icon(icon, color: color, size: 21),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: selected
                        ? Theme.of(context).colorScheme.onSurface
                        : color,
                  ),
                ),
              ),
              if (badge != null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppColors.indigo,
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    '$badge',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/app_controller.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  Future<void> _editAlias(BuildContext context, AppController ctrl) async {
    final controller = TextEditingController(text: ctrl.settings.alias);
    final res = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Device Name'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'My PC / My Phone'),
          onSubmitted: (v) => Navigator.of(ctx).pop(v.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (res != null && res.isNotEmpty) {
      await ctrl.updateAlias(res);
    }
  }

  Future<void> _editPort(BuildContext context, AppController ctrl) async {
    final controller = TextEditingController(text: ctrl.settings.port.toString());
    final res = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Transfer Port'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(hintText: '53317'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(ctx).pop(int.tryParse(controller.text.trim())),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (res != null && res >= 1024 && res <= 65535) {
      await ctrl.updatePort(res);
    }
  }

  Future<void> _pickSaveFolder(BuildContext context, AppController ctrl) async {
    final dir = await FilePicker.platform.getDirectoryPath();
    if (dir != null && dir.isNotEmpty) {
      await ctrl.updateSaveDir(dir);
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
          Text('Settings', style: Theme.of(context).textTheme.headlineMedium),
          const SizedBox(height: 4),
          Text(
            'Customize identity, security, storage, and appearance',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(fontSize: 13.5),
          ),
          const SizedBox(height: 22),

          _SectionHeader('General'),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.badge_rounded, color: AppColors.indigo),
                  title: const Text('Device Name'),
                  subtitle: Text(ctrl.settings.alias),
                  trailing: const Icon(Icons.edit_rounded, size: 18),
                  onTap: () => _editAlias(context, ctrl),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.folder_rounded, color: AppColors.cyan),
                  title: const Text('Save Folder'),
                  subtitle: Text(
                    ctrl.settings.saveDir,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => _pickSaveFolder(context, ctrl),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.settings_ethernet_rounded, color: AppColors.violet),
                  title: const Text('Server Port'),
                  subtitle: Text('${ctrl.settings.port} (UDP discovery: 53318)'),
                  trailing: const Icon(Icons.edit_rounded, size: 18),
                  onTap: () => _editPort(context, ctrl),
                ),
                const Divider(height: 1),
                SwitchListTile(
                  secondary: Icon(
                    ctrl.settings.darkMode
                        ? Icons.dark_mode_rounded
                        : Icons.light_mode_rounded,
                    color: AppColors.amber,
                  ),
                  title: const Text('Dark Mode'),
                  subtitle: const Text('Obsidian Aurora theme'),
                  value: ctrl.settings.darkMode,
                  onChanged: ctrl.toggleDarkMode,
                ),
              ],
            ),
          ),

          const SizedBox(height: 22),
          _SectionHeader('Security & Automation'),
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  secondary: const Icon(Icons.lock_rounded, color: AppColors.amber),
                  title: const Text('PIN Lock'),
                  subtitle: Text(
                    ctrl.settings.pinEnabled
                        ? 'Required for untrusted devices'
                        : 'Anyone on LAN can request approval',
                  ),
                  value: ctrl.settings.pinEnabled,
                  onChanged: ctrl.togglePinEnabled,
                ),
                if (ctrl.settings.pinEnabled) ...[
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.pin_rounded, color: AppColors.amber),
                    title: const Text('Current PIN'),
                    subtitle: Text(
                      ctrl.settings.pinCode,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 3,
                        color: AppColors.amber,
                      ),
                    ),
                    trailing: FilledButton.tonalIcon(
                      onPressed: ctrl.regeneratePin,
                      icon: const Icon(Icons.refresh_rounded, size: 17),
                      label: const Text('New PIN'),
                    ),
                  ),
                ],
                const Divider(height: 1),
                SwitchListTile(
                  secondary: const Icon(Icons.verified_user_rounded, color: AppColors.emerald),
                  title: const Text('Auto-accept from trusted devices'),
                  subtitle: const Text('Skip approval popup for devices you trust'),
                  value: ctrl.settings.autoAcceptTrusted,
                  onChanged: ctrl.toggleAutoAcceptTrusted,
                ),
                const Divider(height: 1),
                SwitchListTile(
                  secondary: const Icon(Icons.content_paste_go_rounded, color: AppColors.cyan),
                  title: const Text('Auto-copy received text'),
                  subtitle: const Text('Copy incoming text & links to clipboard'),
                  value: ctrl.settings.autoCopyText,
                  onChanged: ctrl.toggleAutoCopyText,
                ),
              ],
            ),
          ),

          const SizedBox(height: 22),
          _SectionHeader('Trusted Devices (${ctrl.settings.trustedDevices.length})'),
          Card(
            child: ctrl.settings.trustedDevices.isEmpty
                ? const Padding(
                    padding: EdgeInsets.all(20),
                    child: Center(
                      child: Text(
                        'No trusted devices yet. Check "Trust this device" when accepting a transfer.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                : Column(
                    children: [
                      for (var i = 0; i < ctrl.settings.trustedDevices.length; i++) ...[
                        if (i > 0) const Divider(height: 1),
                        ListTile(
                          leading: Icon(
                            platformIcon(ctrl.settings.trustedDevices[i].platform),
                            color: AppColors.emerald,
                          ),
                          title: Text(ctrl.settings.trustedDevices[i].alias),
                          subtitle: Text(
                            ctrl.settings.trustedDevices[i].platform.toUpperCase(),
                          ),
                          trailing: IconButton(
                            tooltip: 'Remove trust',
                            icon: const Icon(Icons.delete_outline_rounded, color: AppColors.rose),
                            onPressed: () => ctrl.removeTrustedDevice(
                              ctrl.settings.trustedDevices[i].id,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
          ),

          const SizedBox(height: 22),
          Center(
            child: Text(
              'PulseDrop v1.0.0 • Fast Offline LAN File Sharing',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          const SizedBox(height: 80),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String text;
  const _SectionHeader(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        text.toUpperCase(),
        style: const TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.1,
          color: AppColors.indigo,
        ),
      ),
    );
  }
}

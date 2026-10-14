import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../core/app_info.dart';
import '../core/theme.dart';
import '../providers/library_provider.dart';
import '../providers/theme_provider.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(libraryProvider);
    final notifier = ref.read(libraryProvider.notifier);
    final busy = library.isScanning;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Settings'),
        bottom: busy
            ? const PreferredSize(
                preferredSize: Size.fromHeight(2),
                child: LinearProgressIndicator(minHeight: 2),
              )
            : null,
      ),
      body: ListView(
        children: [
          const _SectionHeader('Music folders'),
          if (library.folders.isEmpty)
            const ListTile(
              leading: Icon(Icons.folder_off_outlined),
              title: Text('No folders yet'),
            ),
          for (final folder in library.folders)
            ListTile(
              leading: const Icon(Icons.folder_outlined),
              title: Text(folder, maxLines: 2, overflow: TextOverflow.ellipsis),
              trailing: IconButton(
                tooltip: 'Remove folder',
                icon: const Icon(Icons.close),
                onPressed: busy ? null : () => notifier.removeFolder(folder),
              ),
            ),
          ListTile(
            leading: const Icon(Icons.create_new_folder_outlined),
            title: const Text('Add folder'),
            enabled: !busy,
            onTap: notifier.addFolder,
          ),
          ListTile(
            leading: const Icon(Icons.refresh),
            title: const Text('Rescan folders'),
            subtitle: const Text('Find new MP3 files and remove deleted ones'),
            enabled: !busy && library.folders.isNotEmpty,
            onTap: notifier.rescan,
          ),
          const _SectionHeader('Appearance'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: SegmentedButton<ThemeMode>(
              segments: const [
                ButtonSegment(
                  value: ThemeMode.dark,
                  icon: Icon(Icons.dark_mode_outlined),
                  label: Text('Dark'),
                ),
                ButtonSegment(
                  value: ThemeMode.light,
                  icon: Icon(Icons.light_mode_outlined),
                  label: Text('Light'),
                ),
                ButtonSegment(
                  value: ThemeMode.system,
                  icon: Icon(Icons.brightness_auto_outlined),
                  label: Text('System'),
                ),
              ],
              selected: {ref.watch(themeModeProvider)},
              onSelectionChanged: (selection) =>
                  ref.read(themeModeProvider.notifier).set(selection.single),
            ),
          ),
          const _SectionHeader('About'),
          ListTile(
            leading: const Icon(Icons.info_outline),
            title: const Text('About OffBeat'),
            subtitle: const Text('Version $appVersion'),
            onTap: () => showAboutDialog(
              context: context,
              applicationName: 'OffBeat',
              applicationVersion: appVersion,
              applicationIcon: SvgPicture.asset(
                'assets/logo/offbeat.svg',
                width: 48,
                height: 48,
              ),
              applicationLegalese:
                  'Your music, no internet.\nPlays the MP3 files on your '
                  'device. No account, no streaming.',
            ),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
      child: Text(
        title,
        style: Theme.of(context).textTheme.labelLarge
            ?.copyWith(color: context.colors.primary),
      ),
    );
  }
}

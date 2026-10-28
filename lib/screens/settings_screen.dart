import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:path/path.dart' as p;

import '../core/app_info.dart';
import '../core/theme.dart';
import '../models/song.dart';
import '../providers/library_provider.dart';
import '../providers/theme_provider.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(libraryProvider);
    final notifier = ref.read(libraryProvider.notifier);
    final busy = library.isScanning;
    final songFolders = ref.watch(songFoldersProvider);
    final hiddenFolders = ref.watch(hiddenFoldersProvider);
    final hiddenPaths = ref.watch(hiddenSongsProvider);
    final look = ref.watch(appearanceProvider);
    final appearance = ref.read(appearanceProvider.notifier);
    final hiddenSongs = [
      for (final song in ref.watch(allSongsProvider).value ?? const <Song>[])
        if (hiddenPaths.contains(song.path)) song,
    ];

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
              leading: Icon(Icons.folder_off_rounded),
              title: Text('No folders yet'),
            ),
          for (final folder in library.folders)
            ListTile(
              leading: const Icon(Icons.folder_rounded),
              title: Text(folder, maxLines: 2, overflow: TextOverflow.ellipsis),
              trailing: IconButton(
                tooltip: 'Remove folder',
                icon: const Icon(Icons.close_rounded),
                onPressed: busy ? null : () => notifier.removeFolder(folder),
              ),
            ),
          ListTile(
            leading: const Icon(Icons.create_new_folder_rounded),
            title: const Text('Add folder'),
            enabled: !busy,
            onTap: notifier.addFolder,
          ),
          ListTile(
            leading: const Icon(Icons.search_rounded),
            title: const Text('Scan whole device'),
            subtitle: const Text('Add every MP3 file in all folders'),
            enabled: !busy,
            onTap: notifier.scanDefaultFolders,
          ),
          ListTile(
            leading: const Icon(Icons.refresh_rounded),
            title: const Text('Rescan folders'),
            subtitle: const Text('Find new MP3 files and remove deleted ones'),
            enabled: !busy && library.folders.isNotEmpty,
            onTap: notifier.rescan,
          ),
          if (songFolders.isNotEmpty) ...[
            const _SectionHeader('Folders with songs'),
            for (final MapEntry(key: folder, value: count)
                in songFolders.entries)
              _SongFolderTile(
                folder: folder,
                count: count,
                hidden: hiddenFolders.contains(folder),
                onToggle: () =>
                    ref.read(hiddenFoldersProvider.notifier).toggle(folder),
              ),
          ],
          if (hiddenSongs.isNotEmpty) ...[
            const _SectionHeader('Hidden songs'),
            for (final song in hiddenSongs)
              ListTile(
                leading: const Icon(Icons.music_off_rounded),
                title: Text(
                  song.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(song.artist, maxLines: 1),
                trailing: IconButton(
                  tooltip: 'Show ${song.title}',
                  icon: const Icon(Icons.visibility_rounded),
                  onPressed: () =>
                      ref.read(hiddenSongsProvider.notifier).show([song.path]),
                ),
              ),
          ],
          const _SectionHeader('Appearance'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: SegmentedButton<ThemeMode>(
              segments: const [
                ButtonSegment(
                  value: ThemeMode.dark,
                  icon: Icon(Icons.dark_mode_rounded),
                  label: Text('Dark'),
                ),
                ButtonSegment(
                  value: ThemeMode.light,
                  icon: Icon(Icons.light_mode_rounded),
                  label: Text('Light'),
                ),
                ButtonSegment(
                  value: ThemeMode.system,
                  icon: Icon(Icons.brightness_auto_rounded),
                  label: Text('System'),
                ),
              ],
              selected: {look.mode},
              // Only the default skin follows this setting.
              onSelectionChanged: look.skin == Skin.standard
                  ? (selection) => appearance.setMode(selection.single)
                  : null,
            ),
          ),
          if (look.skin != Skin.standard)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                'The ${look.skin.label} skin is always '
                '${look.skin.brightness == Brightness.dark ? 'dark' : 'light'}.',
                style: TextStyle(color: context.colors.onSurfaceVariant),
              ),
            ),
          const _SubHeader('Skin'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final skin in Skin.values)
                  ChoiceChip(
                    label: Text(skin.label),
                    selected: look.skin == skin,
                    onSelected: (_) => appearance.setSkin(skin),
                  ),
              ],
            ),
          ),
          const _SubHeader('Accent color'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Wrap(
              children: [
                for (final (i, color) in OffBeatColors.accents.indexed)
                  _AccentDot(
                    color: color,
                    label: 'Accent color ${i + 1}',
                    selected: look.accent.toARGB32() == color.toARGB32(),
                    onTap: () => appearance.setAccent(color),
                  ),
              ],
            ),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.palette_rounded),
            title: const Text('Color from cover'),
            subtitle: const Text(
              'The accent follows the cover of the playing song',
            ),
            value: look.accentFromCover,
            onChanged: appearance.setAccentFromCover,
          ),
          const _SectionHeader('About'),
          ListTile(
            leading: const Icon(Icons.info_outline_rounded),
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

/// One folder that holds songs; the eye button hides its songs from the
/// library (the files stay on the device).
class _SongFolderTile extends StatelessWidget {
  const _SongFolderTile({
    required this.folder,
    required this.count,
    required this.hidden,
    required this.onToggle,
  });

  final String folder;
  final int count;
  final bool hidden;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final name = p.basename(folder);
    return Opacity(
      opacity: hidden ? 0.5 : 1,
      child: ListTile(
        leading: Icon(hidden ? Icons.folder_off_rounded : Icons.folder_rounded),
        title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(
          '$count ${count == 1 ? 'song' : 'songs'} · $folder',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: IconButton(
          tooltip: hidden ? 'Show $name' : 'Hide $name',
          icon: Icon(
            hidden ? Icons.visibility_off_rounded : Icons.visibility_rounded,
          ),
          onPressed: onToggle,
        ),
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

class _SubHeader extends StatelessWidget {
  const _SubHeader(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Text(title, style: Theme.of(context).textTheme.titleSmall),
    );
  }
}

/// A round color swatch; the chosen one shows a check mark.
class _AccentDot extends StatelessWidget {
  const _AccentDot({
    required this.color,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final Color color;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: label,
      selected: selected,
      button: true,
      child: InkResponse(
        onTap: onTap,
        radius: 24,
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              border: Border.all(
                color: selected ? context.colors.onSurface : Colors.transparent,
                width: 2,
              ),
            ),
            child: selected
                ? Icon(Icons.check_rounded, size: 20, color: OffBeatColors.ink)
                : null,
          ),
        ),
      ),
    );
  }
}

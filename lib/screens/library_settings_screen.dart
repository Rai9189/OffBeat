import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../models/song.dart';
import '../providers/library_provider.dart';
import 'settings_screen.dart';

/// The folders OffBeat looks in, from Settings → Music folders.
class MusicFoldersScreen extends ConsumerWidget {
  const MusicFoldersScreen({super.key});

  static Route<void> route() =>
      MaterialPageRoute(builder: (_) => const MusicFoldersScreen());

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(libraryProvider);
    final notifier = ref.read(libraryProvider.notifier);
    final busy = library.isScanning;

    return Scaffold(
      appBar: settingsAppBar('Music folders', busy: busy),
      body: ListView(
        children: [
          const SizedBox(height: 8),
          SettingsGroup(
            children: [
              if (library.folders.isEmpty)
                const ListTile(
                  leading: Icon(Icons.folder_off_rounded),
                  title: Text('No folders yet'),
                ),
              for (final folder in library.folders)
                ListTile(
                  leading: const Icon(Icons.folder_rounded),
                  title: Text(
                    folder,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: IconButton(
                    tooltip: 'Remove folder',
                    icon: const Icon(Icons.close_rounded),
                    onPressed: busy
                        ? null
                        : () => notifier.removeFolder(folder),
                  ),
                ),
              ListTile(
                leading: const Icon(Icons.create_new_folder_rounded),
                title: const Text('Add folder'),
                enabled: !busy,
                onTap: notifier.addFolder,
              ),
            ],
          ),
          const SizedBox(height: 16),
          SettingsGroup(
            children: [
              ListTile(
                leading: const Icon(Icons.search_rounded),
                title: const Text('Scan whole device'),
                subtitle: const Text('Add every MP3 file in all folders'),
                enabled: !busy,
                onTap: notifier.scanDefaultFolders,
              ),
            ],
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

/// Hide whole folders or bring back hidden songs, from Settings → Hidden
/// folders & songs. The files stay on the device.
class HiddenScreen extends ConsumerWidget {
  const HiddenScreen({super.key});

  static Route<void> route() =>
      MaterialPageRoute(builder: (_) => const HiddenScreen());

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final busy = ref.watch(libraryProvider).isScanning;
    final songFolders = ref.watch(songFoldersProvider);
    final hiddenFolders = ref.watch(hiddenFoldersProvider);
    final hiddenPaths = ref.watch(hiddenSongsProvider);
    final hiddenSongs = [
      for (final song in ref.watch(allSongsProvider).value ?? const <Song>[])
        if (hiddenPaths.contains(song.path)) song,
    ];

    return Scaffold(
      appBar: settingsAppBar('Hidden folders & songs', busy: busy),
      body: ListView(
        children: [
          const SettingsSectionHeader('Folders with songs'),
          SettingsGroup(
            children: [
              if (songFolders.isEmpty)
                const ListTile(title: Text('No songs yet')),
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
          ),
          const SettingsSectionHeader('Hidden songs'),
          SettingsGroup(
            children: [
              if (hiddenSongs.isEmpty)
                const ListTile(
                  title: Text('None. Hide a song from its ⋮ menu.'),
                ),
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
                    onPressed: () => ref
                        .read(hiddenSongsProvider.notifier)
                        .show([song.path]),
                  ),
                ),
            ],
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

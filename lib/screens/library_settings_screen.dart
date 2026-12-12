import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../models/song.dart';
import '../providers/library_provider.dart';
import '../widgets/dialogs.dart';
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
    final sort = ref.watch(librarySortProvider);
    final songFolders = ref.watch(songFoldersProvider);

    return Scaffold(
      appBar: settingsAppBar('Music folders', busy: busy),
      body: ListView(
        children: [
          const SizedBox(height: 8),
          SettingsGroup(
            children: [
              if (library.folders.isEmpty)
                const ListTile(
                  leading: Icon(Icons.folder_off_outlined),
                  title: Text('No folders yet'),
                ),
              for (final folder in library.folders)
                Tooltip(
                  message: folder,
                  child: ListTile(
                    leading: const Icon(Icons.folder_outlined),
                    title: Text(
                      p.basename(folder),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      '${storageName(folder)} · '
                      '${_songsIn(folder, songFolders)} songs',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: IconButton(
                      tooltip: 'Remove folder',
                      icon: const Icon(Icons.close_rounded),
                      onPressed: busy
                          ? null
                          : () => _confirmRemove(context, ref, folder),
                    ),
                  ),
                ),
              ListTile(
                leading: const Icon(Icons.create_new_folder_outlined),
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
                subtitle: const Text('Add every music file in all folders'),
                enabled: !busy,
                onTap: notifier.scanDefaultFolders,
              ),
            ],
          ),
          // Moved here from the Sort sheet, which stays short.
          const SettingsSectionHeader('Sorting'),
          SettingsGroup(
            children: [
              SwitchListTile(
                title: const Text('Titles starting with a symbol go to #'),
                subtitle: const Text(
                  'Off: the symbol is skipped, so "Fight" sorts under F. '
                  'Numbers and other scripts are always under #.',
                ),
                value: sort.symbolsLast,
                onChanged: (value) => ref
                    .read(librarySortProvider.notifier)
                    .set(sort.copyWith(symbolsLast: value)),
              ),
            ],
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

/// Song folders at or under [folder].
Iterable<String> _foldersUnder(String folder, Map<String, int> songFolders) =>
    songFolders.keys.where((f) => f == folder || p.isWithin(folder, f));

int _songsIn(String folder, Map<String, int> songFolders) => _foldersUnder(
  folder,
  songFolders,
).fold(0, (sum, f) => sum + songFolders[f]!);

/// "Internal storage" or "SD card" on Android, else the parent folder.
String storageName(String folder) {
  if (folder.startsWith('/storage/emulated/')) return 'Internal storage';
  if (folder.startsWith('/storage/')) return 'SD card';
  return p.dirname(folder);
}

/// The folder [folder] is in, or its storage when it sits at the top of
/// one: tells apart two folders with the same name.
String _placeOf(String folder) {
  final parent = p.dirname(folder);
  final atTop =
      RegExp(r'^/storage/(emulated/\d+|[^/]+)$').hasMatch(parent) ||
      p.dirname(parent) == parent;
  return atTop ? storageName(folder) : p.basename(parent);
}

/// Removing a folder drops its songs from playlists and favorites too
/// (the database cascades), and adding it back doesn't restore them. So
/// say so, and offer hiding, which keeps them.
Future<void> _confirmRemove(
  BuildContext context,
  WidgetRef ref,
  String folder,
) async {
  final songFolders = ref.read(songFoldersProvider);
  final count = _songsIn(folder, songFolders);
  final choice = await showDialog<String>(
    context: context,
    builder: (context) => GlassAlert(
      title: 'Remove "${p.basename(folder)}"?',
      content: Text(
        'Its $count ${count == 1 ? 'song leaves' : 'songs leave'} your '
        'library, your playlists and Favorites. The files stay on the '
        'device.\n\nTo keep them in playlists, hide the folder instead.',
      ),
      actions: [
        GlassAlertAction(
          'Hide instead',
          bold: true,
          onTap: () => Navigator.of(context).pop('hide'),
        ),
        GlassAlertAction(
          'Remove',
          destructive: true,
          onTap: () => Navigator.of(context).pop('remove'),
        ),
        GlassAlertAction('Cancel', onTap: () => Navigator.of(context).pop()),
      ],
    ),
  );
  switch (choice) {
    case 'hide':
      await ref
          .read(hiddenFoldersProvider.notifier)
          .hide(_foldersUnder(folder, songFolders));
    case 'remove':
      await ref.read(libraryProvider.notifier).removeFolder(folder);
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
                  twin: songFolders.keys
                      .where((f) => p.basename(f) == p.basename(folder))
                      .skip(1)
                      .isNotEmpty,
                  hidden: hiddenFolders.contains(folder),
                  onToggle: () =>
                      ref.read(hiddenFoldersProvider.notifier).toggle(folder),
                ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(32, 8, 32, 0),
            child: Text(
              'Switched on: shown in your library.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          Padding(
            // The header pads itself; this only keeps Show all off the edge.
            padding: const EdgeInsets.only(right: 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                const Expanded(child: SettingsSectionHeader('Hidden songs')),
                if (hiddenSongs.length > 1)
                  TextButton(
                    onPressed: () => ref
                        .read(hiddenSongsProvider.notifier)
                        .show(hiddenSongs.map((s) => s.path)),
                    child: const Text('Show all'),
                  ),
              ],
            ),
          ),
          SettingsGroup(
            children: [
              if (hiddenSongs.isEmpty)
                const ListTile(
                  title: Text('None. Hide a song from its ⋮ menu.'),
                ),
              for (final song in hiddenSongs)
                ListTile(
                  leading: const Icon(Icons.music_off_outlined),
                  title: Text(
                    song.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(song.artist, maxLines: 1),
                  trailing: TextButton(
                    child: Text('Show', semanticsLabel: 'Show ${song.title}'),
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

/// One folder that holds songs; the switch hides its songs from the
/// library (the files stay on the device).
class _SongFolderTile extends StatelessWidget {
  const _SongFolderTile({
    required this.folder,
    required this.count,
    required this.hidden,
    required this.onToggle,
    this.twin = false,
  });

  final String folder;
  final int count;
  final bool hidden;

  /// Another folder has the same name: say which folder this one is in.
  final bool twin;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final name = p.basename(folder);
    return Tooltip(
      message: folder,
      child: ListTile(
        leading: Icon(
          hidden ? Icons.folder_off_outlined : Icons.folder_outlined,
        ),
        title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(
          '$count ${count == 1 ? 'song' : 'songs'} · '
          '${twin ? _placeOf(folder) : storageName(folder)}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: Switch(value: !hidden, onChanged: (_) => onToggle()),
      ),
    );
  }
}

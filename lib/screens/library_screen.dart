import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:just_audio/just_audio.dart';

import '../core/theme.dart';
import '../models/song.dart';
import '../providers/library_provider.dart';
import '../providers/player_provider.dart';
import '../widgets/player_controls.dart';
import '../widgets/seek_bar.dart';

class LibraryScreen extends ConsumerWidget {
  const LibraryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(libraryProvider);

    ref.listen(libraryProvider.select((s) => s.message), (_, message) {
      if (message == null) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
    });

    final hasSongs = library.songs.isNotEmpty;

    return Scaffold(
      appBar: AppBar(
        title: const Text('OffBeat'),
        actions: [
          if (hasSongs) ...[
            IconButton(
              tooltip: 'Rescan folders',
              icon: const Icon(Icons.refresh),
              onPressed: library.isScanning
                  ? null
                  : () => ref.read(libraryProvider.notifier).rescan(),
            ),
            IconButton(
              tooltip: 'Add folder',
              icon: const Icon(Icons.create_new_folder_outlined),
              onPressed: library.isScanning
                  ? null
                  : () => ref.read(libraryProvider.notifier).addFolder(),
            ),
          ],
        ],
        bottom: library.isScanning
            ? const PreferredSize(
                preferredSize: Size.fromHeight(2),
                child: LinearProgressIndicator(minHeight: 2),
              )
            : null,
      ),
      body: hasSongs
          ? _SongList(songs: library.songs)
          : _EmptyLibrary(isScanning: library.isScanning),
      bottomNavigationBar: hasSongs ? const _PlayerPanel() : null,
    );
  }
}

class _SongList extends ConsumerWidget {
  const _SongList({required this.songs});

  final List<Song> songs;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currentSong = ref.watch(currentSongProvider).value;

    return ListView.builder(
      itemCount: songs.length,
      itemBuilder: (context, index) {
        final song = songs[index];
        final isCurrent = song == currentSong;
        return ListTile(
          selected: isCurrent,
          selectedColor: OffBeatColors.accent,
          leading: Icon(isCurrent ? Icons.equalizer : Icons.music_note),
          title: Text(song.title, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(
            song.folderName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: OffBeatColors.textSecondary),
          ),
          onTap: () => _play(context, ref, index),
        );
      },
    );
  }

  Future<void> _play(BuildContext context, WidgetRef ref, int index) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(audioHandlerProvider).playQueue(songs, index);
    } on PlayerException {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text("Can't play ${songs[index].title}")),
        );
    }
  }
}

class _EmptyLibrary extends ConsumerWidget {
  const _EmptyLibrary({required this.isScanning});

  final bool isScanning;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    final notifier = ref.read(libraryProvider.notifier);

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SvgPicture.asset(
              'assets/logo/offbeat.svg',
              width: 120,
              height: 120,
              semanticsLabel: 'OffBeat logo',
            ),
            const SizedBox(height: 24),
            Text(
              isScanning ? 'Looking for music…' : 'No music yet',
              style: textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            Text(
              'Scan your Music and Download folders, '
              'or pick a folder with your MP3 files.',
              textAlign: TextAlign.center,
              style: textTheme.bodyMedium?.copyWith(
                color: OffBeatColors.textSecondary,
              ),
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: isScanning ? null : notifier.scanDefaultFolders,
              icon: const Icon(Icons.search),
              label: const Text('Scan my music'),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: isScanning ? null : notifier.addFolder,
              icon: const Icon(Icons.folder_open),
              label: const Text('Choose music folder'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Simple player at the bottom of the screen. Becomes the mini player and
/// the Now Playing screen in week 3.
class _PlayerPanel extends ConsumerWidget {
  const _PlayerPanel();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final song = ref.watch(currentSongProvider).value;
    if (song == null) return const SizedBox.shrink();

    final handler = ref.watch(audioHandlerProvider);
    final position = ref.watch(positionProvider).value ?? Duration.zero;
    final duration = ref.watch(durationProvider).value ?? Duration.zero;

    return Material(
      color: OffBeatColors.surface,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                song.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              SeekBar(
                position: position,
                duration: duration,
                onSeek: handler.seek,
              ),
              const PlayerControls(),
            ],
          ),
        ),
      ),
    );
  }
}

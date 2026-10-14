import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:just_audio/just_audio.dart';

import '../core/theme.dart';
import '../models/song.dart';
import '../providers/library_provider.dart';
import '../providers/player_provider.dart';
import '../widgets/mini_player.dart';
import '../widgets/song_tile.dart';
import 'now_playing_screen.dart';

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

    ref.listen(failedSongProvider, (_, failed) {
      final song = failed.value;
      if (song == null) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text("Skipped \"${song.title}\": can't play this file"),
          ),
        );
    });

    final songs = ref.watch(songsProvider).value ?? const <Song>[];
    final hasSongs = songs.isNotEmpty;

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
          ? _SongList(songs: songs)
          : _EmptyLibrary(isScanning: library.isScanning),
      bottomNavigationBar: hasSongs
          ? MiniPlayer(
              onTap: () => Navigator.of(context).push(NowPlayingScreen.route()),
            )
          : null,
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
        return SongTile(
          song: song,
          isCurrent: song == currentSong,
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

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../core/theme.dart';
import '../models/song.dart';
import '../providers/library_provider.dart';
import '../widgets/song_list.dart';

/// All songs, or a welcome screen when the library is still empty.
class LibraryScreen extends ConsumerWidget {
  const LibraryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(libraryProvider);
    final songs = ref.watch(songsProvider).value ?? const <Song>[];
    final hasSongs = songs.isNotEmpty;

    return Scaffold(
      appBar: AppBar(
        title: const Text('OffBeat'),
        actions: [
          if (hasSongs)
            IconButton(
              tooltip: 'Rescan folders',
              icon: const Icon(Icons.refresh),
              onPressed: library.isScanning
                  ? null
                  : () => ref.read(libraryProvider.notifier).rescan(),
            ),
        ],
        bottom: library.isScanning
            ? const PreferredSize(
                preferredSize: Size.fromHeight(2),
                child: LinearProgressIndicator(minHeight: 2),
              )
            : null,
      ),
      body: hasSongs
          ? SongList(songs: songs)
          : _EmptyLibrary(isScanning: library.isScanning),
    );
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

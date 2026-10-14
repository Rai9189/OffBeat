import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';

import '../models/song.dart';
import '../providers/database_provider.dart';
import '../providers/player_provider.dart';
import 'song_actions.dart';
import 'song_tile.dart';

/// A scrollable list of songs. Tapping a song plays this list as the queue,
/// starting at that song; long-press opens more actions.
class SongList extends ConsumerWidget {
  const SongList({super.key, required this.songs, this.emptyText});

  final List<Song> songs;

  /// Shown in the middle when [songs] is empty.
  final String? emptyText;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (songs.isEmpty && emptyText != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(emptyText!, textAlign: TextAlign.center),
        ),
      );
    }

    final currentSong = ref.watch(currentSongProvider).value;
    final isPlaying = ref.watch(playerStateProvider).value?.playing ?? false;

    return ListView.builder(
      itemCount: songs.length,
      // All rows have the same height; measuring one keeps scrolling smooth
      // in libraries with hundreds of songs.
      prototypeItem: songs.isEmpty ? null : SongTile(song: songs.first),
      itemBuilder: (context, index) {
        final song = songs[index];
        return SongTile(
          song: song,
          isCurrent: song == currentSong,
          isPlaying: isPlaying,
          onTap: () => playSongs(context, ref, songs, index),
          onLongPress: () => showSongActions(context, ref, song),
          onToggleFavorite: () => ref
              .read(songRepositoryProvider)
              .setFavorite(song.path, !song.isFavorite),
        );
      },
    );
  }
}

/// Plays [songs] as the queue from [index]; shows a snackbar when the file
/// can't be played.
Future<void> playSongs(
  BuildContext context,
  WidgetRef ref,
  List<Song> songs,
  int index,
) async {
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

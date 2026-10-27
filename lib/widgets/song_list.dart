import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';

import '../core/theme.dart';
import '../models/song.dart';
import '../providers/database_provider.dart';
import '../providers/player_provider.dart';
import 'song_actions.dart';
import 'song_tile.dart';

/// A scrollable list of songs with Play all and Shuffle buttons on top.
/// Tapping a song plays this list as the queue, starting at that song; ⋮
/// opens more actions; long-press starts selecting several songs.
class SongList extends ConsumerStatefulWidget {
  const SongList({super.key, required this.songs, this.emptyText, this.title});

  final List<Song> songs;

  /// Shown in the middle when [songs] is empty.
  final String? emptyText;

  /// Shown left of the Play all and Shuffle buttons, e.g. "128 songs".
  final String? title;

  @override
  ConsumerState<SongList> createState() => _SongListState();
}

class _SongListState extends ConsumerState<SongList> {
  /// Paths of the selected songs; selecting is on while it's not empty.
  Set<String> _selected = {};

  bool get _selecting => _selected.isNotEmpty;

  void _toggle(Song song) => setState(() {
    _selected = _selected.contains(song.path)
        ? ({..._selected}..remove(song.path))
        : {..._selected, song.path};
  });

  void _clearSelection() => setState(() => _selected = {});

  @override
  void didUpdateWidget(SongList oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Drop selected songs that left the list (e.g. after hiding them).
    final paths = {for (final song in widget.songs) song.path};
    if (_selected.any((path) => !paths.contains(path))) {
      _selected = _selected.intersection(paths);
    }
  }

  @override
  Widget build(BuildContext context) {
    final songs = widget.songs;
    if (songs.isEmpty && widget.emptyText != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(widget.emptyText!, textAlign: TextAlign.center),
        ),
      );
    }

    final currentSong = ref.watch(currentSongProvider).value;
    final isPlaying = ref.watch(playerStateProvider).value?.playing ?? false;

    return PopScope(
      // Back leaves selecting instead of the screen.
      canPop: !_selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _clearSelection();
      },
      child: Column(
        children: [
          if (_selecting)
            _SelectionBar(
              selected: [
                for (final song in songs)
                  if (_selected.contains(song.path)) song,
              ],
              onDone: _clearSelection,
            )
          else if (songs.isNotEmpty)
            PlayAllBar(songs: songs, title: widget.title),
          Expanded(
            child: ListView.builder(
              itemCount: songs.length,
              // All rows have the same height; measuring one keeps scrolling
              // smooth in libraries with hundreds of songs.
              prototypeItem: songs.isEmpty ? null : SongTile(song: songs.first),
              itemBuilder: (context, index) {
                final song = songs[index];
                final selected = _selected.contains(song.path);
                return Material(
                  color: selected
                      ? context.colors.primary.withValues(alpha: 0.15)
                      : Colors.transparent,
                  child: SongTile(
                    song: song,
                    isCurrent: song == currentSong,
                    isPlaying: isPlaying,
                    onTap: _selecting
                        ? () => _toggle(song)
                        : () => playSongs(context, ref, songs, index),
                    onLongPress: () => _toggle(song),
                    onToggleFavorite: _selecting
                        ? null
                        : () => ref
                              .read(songRepositoryProvider)
                              .setFavorite(song.path, !song.isFavorite),
                    trailing: _selecting
                        ? Checkbox(
                            value: selected,
                            onChanged: (_) => _toggle(song),
                          )
                        : SongMoreButton(song: song),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// The ⋮ button that opens a song's actions.
class SongMoreButton extends ConsumerWidget {
  const SongMoreButton({super.key, required this.song});

  final Song song;

  @override
  Widget build(BuildContext context, WidgetRef ref) => IconButton(
    tooltip: 'More',
    icon: const Icon(Icons.more_vert),
    onPressed: () => showSongActions(context, ref, song),
  );
}

/// "128 songs" with Shuffle and Play all buttons.
class PlayAllBar extends ConsumerWidget {
  const PlayAllBar({super.key, required this.songs, this.title});

  final List<Song> songs;
  final String? title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title ?? '',
              style: Theme.of(context).textTheme.labelLarge
                  ?.copyWith(color: context.colors.onSurfaceVariant),
            ),
          ),
          TextButton.icon(
            onPressed: () => ref.read(audioHandlerProvider).shuffleAll(songs),
            icon: const Icon(Icons.shuffle),
            label: const Text('Shuffle'),
          ),
          FilledButton.tonalIcon(
            onPressed: () => ref.read(audioHandlerProvider).playAll(songs),
            icon: const Icon(Icons.play_arrow_rounded),
            label: const Text('Play all'),
          ),
        ],
      ),
    );
  }
}

/// Replaces [PlayAllBar] while songs are selected.
class _SelectionBar extends ConsumerWidget {
  const _SelectionBar({required this.selected, required this.onDone});

  final List<Song> selected;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Runs an action on the selected songs, then stops selecting. Waits for
    // it, so the bar (and its context) stays while the action asks
    // something, e.g. the delete confirmation.
    VoidCallback run(Future<void> Function(List<Song>) action) => () async {
      await action(selected);
      if (context.mounted) onDone();
    };

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Cancel',
            icon: const Icon(Icons.close),
            onPressed: onDone,
          ),
          Expanded(
            child: Text(
              '${selected.length} selected',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          IconButton(
            tooltip: 'Play next',
            icon: const Icon(Icons.queue_play_next),
            onPressed: run((songs) => playNext(context, ref, songs)),
          ),
          IconButton(
            tooltip: 'Add to queue',
            icon: const Icon(Icons.add_to_queue),
            onPressed: run((songs) => addToQueue(context, ref, songs)),
          ),
          IconButton(
            tooltip: 'Add to playlist',
            icon: const Icon(Icons.playlist_add),
            onPressed: run((songs) => showAddToPlaylist(context, ref, songs)),
          ),
          IconButton(
            tooltip: 'Hide',
            icon: const Icon(Icons.visibility_off_outlined),
            onPressed: run((songs) => hideSongs(context, ref, songs)),
          ),
          IconButton(
            tooltip: 'Delete from device',
            icon: const Icon(Icons.delete_outline),
            onPressed: run((songs) => deleteSongs(context, ref, songs)),
          ),
        ],
      ),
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

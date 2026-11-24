import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme.dart';
import '../models/playlist.dart';
import '../models/song.dart';
import '../providers/database_provider.dart';
import '../providers/player_provider.dart';
import '../providers/playlist_provider.dart';
import '../widgets/cover_art.dart';
import '../widgets/empty_state.dart';
import '../widgets/mini_player.dart';
import '../widgets/song_list.dart';
import '../widgets/song_tile.dart';
import 'now_playing_screen.dart';
import 'playlists_screen.dart';

/// Songs of one playlist. Drag the handle to reorder, swipe to remove.
class PlaylistDetailScreen extends ConsumerStatefulWidget {
  const PlaylistDetailScreen({super.key, required this.playlistId});

  final int playlistId;

  static Route<void> route(int playlistId) => MaterialPageRoute(
    builder: (_) => PlaylistDetailScreen(playlistId: playlistId),
  );

  @override
  ConsumerState<PlaylistDetailScreen> createState() =>
      _PlaylistDetailScreenState();
}

class _PlaylistDetailScreenState extends ConsumerState<PlaylistDetailScreen> {
  /// Local copy of the order, so a drag shows instantly instead of waiting
  /// for the database round trip.
  List<Song>? _songs;

  int get _id => widget.playlistId;

  @override
  Widget build(BuildContext context) {
    final playlist = ref.watch(playlistProvider(_id)).value;
    ref.listen(playlistSongsProvider(_id), (_, next) {
      if (next.hasValue) setState(() => _songs = next.value);
    });
    final songs = _songs ?? ref.watch(playlistSongsProvider(_id)).value ?? [];
    final currentSong = ref.watch(currentSongProvider).value;
    final isPlaying = ref.watch(playerStateProvider).value?.playing ?? false;

    return Scaffold(
      appBar: AppBar(
        actions: [
          // Delete sits behind ⋮, away from a stray tap.
          if (playlist != null)
            PopupMenuButton<_Action>(
              tooltip: 'More',
              onSelected: (action) async {
                switch (action) {
                  case _Action.rename:
                    await renamePlaylist(context, ref, playlist);
                  case _Action.delete:
                    final navigator = Navigator.of(context);
                    if (await deletePlaylist(context, ref, playlist)) {
                      navigator.pop();
                    }
                }
              },
              itemBuilder: (context) => const [
                PopupMenuItem(value: _Action.rename, child: Text('Rename')),
                PopupMenuItem(
                  value: _Action.delete,
                  child: Text('Delete playlist'),
                ),
              ],
            ),
        ],
      ),
      bottomNavigationBar: MiniPlayer(
        onTap: () => Navigator.of(context).push(NowPlayingScreen.route()),
      ),
      body: songs.isEmpty
          ? Column(
              children: [
                _Header(playlist: playlist),
                const Expanded(
                  child: EmptyState(
                    icon: Icons.music_note_rounded,
                    title: 'This playlist is empty',
                    hint: 'Tap ⋮ next to a song in your library to add it.',
                  ),
                ),
              ],
            )
          : ReorderableListView.builder(
              buildDefaultDragHandles: false,
              header: Column(
                children: [
                  _Header(playlist: playlist),
                  PlayAllBar(songs: songs),
                ],
              ),
              itemCount: songs.length,
              onReorderItem: (oldIndex, newIndex) =>
                  _move(songs, oldIndex, newIndex),
              itemBuilder: (context, index) {
                final song = songs[index];
                return Dismissible(
                  key: ValueKey(song.path),
                  direction: DismissDirection.endToStart,
                  background: Container(
                    color: context.colors.surfaceContainer,
                    alignment: Alignment.centerRight,
                    padding: const EdgeInsets.only(right: 24),
                    child: const Icon(Icons.remove_circle_outline_rounded),
                  ),
                  onDismissed: (_) => _remove(songs, song),
                  child: SongRightClick(
                    song: song,
                    child: SongTile(
                      song: song,
                      isCurrent: song == currentSong,
                      isPlaying: isPlaying,
                      onTap: () => playSongs(context, ref, songs, index),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SongMoreButton(song: song),
                          ReorderableDragStartListener(
                            index: index,
                            child: const Padding(
                              padding: EdgeInsets.all(12),
                              child: Icon(Icons.drag_handle_rounded),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
    );
  }

  void _move(List<Song> songs, int oldIndex, int newIndex) {
    final reordered = [...songs];
    reordered.insert(newIndex, reordered.removeAt(oldIndex));
    setState(() => _songs = reordered);
    ref.read(playlistRepositoryProvider).reorder(_id, [
      for (final song in reordered) song.path,
    ]);
  }

  void _remove(List<Song> songs, Song song) {
    setState(() => _songs = [...songs]..remove(song));
    ref.read(playlistRepositoryProvider).removeSong(_id, song.path);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('Removed "${song.title}"'),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () async {
              final repo = ref.read(playlistRepositoryProvider);
              await repo.addSong(_id, song.path);
              await repo.reorder(_id, [for (final s in songs) s.path]);
            },
          ),
        ),
      );
  }
}

enum _Action { rename, delete }

/// The playlist's cover and name above its songs.
class _Header extends StatelessWidget {
  const _Header({required this.playlist});

  final Playlist? playlist;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Column(
        children: [
          // Small enough that the first songs still show without scrolling.
          CoverArt(
            coverPath: playlist?.coverPath,
            title: playlist?.name,
            size: 160,
            borderRadius: Radii.medium,
          ),
          const SizedBox(height: 16),
          Text(
            playlist?.name ?? '',
            maxLines: 2,
            textAlign: TextAlign.center,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.headlineSmall,
          ),
        ],
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/layout.dart';
import '../core/theme.dart';
import '../models/song.dart';
import '../providers/database_provider.dart';
import '../providers/player_provider.dart';
import '../providers/playlist_provider.dart';
import '../widgets/collection_header.dart';
import '../widgets/dialogs.dart';
import '../widgets/empty_state.dart';
import '../widgets/mini_player.dart';
import '../widgets/playlist_cover.dart';
import '../widgets/song_list.dart';
import '../widgets/song_tile.dart';
import '../widgets/suggested_songs.dart';
import 'now_playing_screen.dart';
import 'playlists_screen.dart';
import '../widgets/toast.dart';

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
    final wide = context.isWideLayout;
    final showPlays = songs.any((song) => song.playCount > 0);
    final showAlbum = showAlbumColumn(songs);
    final currentSong = ref.watch(currentSongProvider).value;
    final isPlaying = ref.watch(playerStateProvider).value?.playing ?? false;

    // Under a short playlist, songs to add with one click.
    final suggested = songs.length >= 15
        ? null
        : SuggestedSongs(
            inList: {for (final song in songs) song.path},
            addTooltip: 'Add to this playlist',
            addIcon: Icons.add_rounded,
            showAlbum: showAlbum,
            showPlays: showPlays,
            onAdd: (song) =>
                ref.read(playlistRepositoryProvider).addSong(_id, song.path),
          );

    final header = CollectionHeader(
      coverPath: playlist?.coverPath,
      title: playlist?.name ?? '',
      meta: ['Playlist', songsAndLength(songs)].join(' · '),
      songs: songs,
    );

    return CollectionPage(
      title: playlist?.name ?? '',
      actions: [
        // Delete sits behind ⋮, away from a stray tap.
        if (playlist != null)
          IconButton(
            tooltip: 'More',
            icon: const Icon(Icons.more_vert_rounded),
            onPressed: () => showActionSheet(
              context,
              title: playlist.name,
              subtitle: songsAndLength(songs),
              actions: [
                (
                  icon: Icons.edit_outlined,
                  label: 'Rename',
                  onTap: () => renamePlaylist(context, ref, playlist),
                  destructive: false,
                ),
                (
                  icon: Icons.image_outlined,
                  label: 'Change cover',
                  onTap: () =>
                      changePlaylistCover(context, ref, playlist, songs),
                  destructive: false,
                ),
                (
                  icon: Icons.delete_outline_rounded,
                  label: 'Delete playlist',
                  onTap: () async {
                    final navigator = Navigator.of(context);
                    if (await deletePlaylist(context, ref, playlist)) {
                      navigator.pop();
                    }
                  },
                  destructive: true,
                ),
              ],
            ),
          ),
      ],
      bottom: MiniPlayer(
        onTap: () =>
            Navigator.of(context)
                .push(NowPlayingScreen.route(wide: context.isWideLayout)),
      ),
      body: (scroll) => songs.isEmpty
          ? ListView(
              controller: scroll,
              padding: EdgeInsets.zero,
              children: [
                header,
                const SizedBox(
                  height: 240,
                  child: EmptyState(
                    icon: Icons.music_note_outlined,
                    title: 'This playlist is empty',
                    hint: 'Tap ⋮ next to a song in your library to add it.',
                  ),
                ),
                ?suggested,
              ],
            )
          : ReorderableListView.builder(
              scrollController: scroll,
              // The header makes its own room under the top bar.
              padding: EdgeInsets.only(
                bottom: MediaQuery.paddingOf(context).bottom + 16,
              ),
              buildDefaultDragHandles: false,
              footer: suggested,
              // On a laptop the songs are a table, like the Library's.
              header: wide
                  ? Column(
                      children: [
                        header,
                        SongTableHeader(
                          sort: null,
                          onSort: null,
                          showPlays: showPlays,
                          showAlbum: showAlbum,
                        ),
                      ],
                    )
                  : header,
              itemCount: songs.length,
              onReorderItem: (oldIndex, newIndex) =>
                  _move(songs, oldIndex, newIndex),
              itemBuilder: (context, index) {
                final song = songs[index];
                void play() =>
                    playSongs(context, ref, songs, index, from: playlist?.name);
                void remove() => _remove(songs, song);
                final more = SongMoreButton(
                  song: song,
                  onRemoveFromPlaylist: remove,
                );
                // The laptop drags the row itself, as desktop players do;
                // no handle column, so the table lines up with the Library's.
                final actions = wide
                    ? more
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          more,
                          ReorderableDragStartListener(
                            index: index,
                            child: const Padding(
                              padding: EdgeInsets.all(12),
                              child: Icon(Icons.drag_handle_rounded),
                            ),
                          ),
                        ],
                      );
                return Dismissible(
                  key: ValueKey(song.path),
                  direction: DismissDirection.endToStart,
                  background: Container(
                    color: context.colors.surfaceContainer,
                    alignment: Alignment.centerRight,
                    padding: const EdgeInsets.only(right: 24),
                    child: const Icon(Icons.remove_circle_outline_rounded),
                  ),
                  onDismissed: (_) => remove(),
                  child: SongRightClick(
                    song: song,
                    onRemoveFromPlaylist: remove,
                    child: wide
                        ? ReorderableDragStartListener(
                            index: index,
                            child: SongTableRow(
                              song: song,
                              index: index,
                              isCurrent: song == currentSong,
                              isPlaying: isPlaying,
                              showPlays: showPlays,
                              showAlbum: showAlbum,
                              onTap: play,
                              onFavorite: () => ref
                                  .read(songRepositoryProvider)
                                  .setFavorite(song.path, !song.isFavorite),
                              trailing: actions,
                            ),
                          )
                        : SongTile(
                            song: song,
                            isCurrent: song == currentSong,
                            isPlaying: isPlaying,
                            onTap: play,
                            trailing: actions,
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
        toast(
          'Removed "${song.title}"',
          actionLabel: 'Undo',
          onAction: () async {
            final repo = ref.read(playlistRepositoryProvider);
            await repo.addSong(_id, song.path);
            await repo.reorder(_id, [for (final s in songs) s.path]);
          },
        ),
      );
  }
}

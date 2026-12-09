import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/layout.dart';
import '../core/theme.dart';
import '../models/song.dart';
import '../providers/database_provider.dart';
import '../providers/library_provider.dart';
import '../providers/player_provider.dart';
import 'song_list.dart';
import 'song_tile.dart';

/// Under a short list (Favorites, a playlist): the songs played most that
/// aren't in it yet, each a click from being added. Fills what was an
/// empty page under a few songs with something to do.
class SuggestedSongs extends ConsumerStatefulWidget {
  const SuggestedSongs({
    super.key,
    required this.inList,
    required this.addTooltip,
    required this.addIcon,
    required this.onAdd,
    this.showAlbum = false,
    this.showPlays = true,
    this.trailingWidth = 48,
  });

  /// Paths of the songs already in the list.
  final Set<String> inList;
  final String addTooltip;
  final IconData addIcon;
  final void Function(Song song) onAdd;

  /// The list's own table columns, so these rows line up with its rows.
  final bool showAlbum;
  final bool showPlays;
  final double trailingWidth;

  /// How many to suggest at first, and how many more each Show more adds:
  /// about a laptop screen's worth under a short list.
  static const count = 10;

  @override
  ConsumerState<SuggestedSongs> createState() => _SuggestedSongsState();
}

class _SuggestedSongsState extends ConsumerState<SuggestedSongs> {
  var _shown = SuggestedSongs.count;

  @override
  Widget build(BuildContext context) {
    final widget = this.widget;
    final songs = [
      for (final song in ref.watch(songsProvider).value ?? const <Song>[])
        if (!widget.inList.contains(song.path)) song,
    ]..sort((a, b) => b.playCount.compareTo(a.playCount));
    final picks = songs.take(_shown).toList();
    if (picks.isEmpty) return const SizedBox.shrink();
    final currentSong = ref.watch(currentSongProvider).value;
    final isPlaying = ref.watch(playerStateProvider).value?.playing ?? false;
    final table = context.isWideLayout;
    final textTheme = Theme.of(context).textTheme;

    return Padding(
      padding: const EdgeInsets.only(top: 24, bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 2),
            child: Text('Suggested', style: textTheme.titleLarge),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              'Songs you play often that aren’t here yet',
              style: textTheme.bodySmall?.copyWith(
                color: context.colors.onSurfaceVariant,
              ),
            ),
          ),
          for (final (i, song) in picks.indexed)
            Builder(
              builder: (context) {
                void play() =>
                    playSongs(context, ref, picks, i, from: 'Suggested');
                final add = IconButton(
                  tooltip: widget.addTooltip,
                  icon: Icon(widget.addIcon),
                  onPressed: () => widget.onAdd(song),
                );
                return SongRightClick(
                  song: song,
                  child: table
                      ? SongTableRow(
                          song: song,
                          index: i,
                          isCurrent: song == currentSong,
                          isPlaying: isPlaying,
                          onTap: play,
                          showAlbum: widget.showAlbum,
                          showPlays: widget.showPlays,
                          trailing: add,
                          trailingWidth: widget.trailingWidth,
                          onFavorite: () => ref
                              .read(songRepositoryProvider)
                              .setFavorite(song.path, !song.isFavorite),
                        )
                      : SongTile(
                          song: song,
                          isCurrent: song == currentSong,
                          isPlaying: isPlaying,
                          onTap: play,
                          trailing: add,
                        ),
                );
              },
            ),
          if (songs.length > picks.length)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 16, 0),
              child: TextButton.icon(
                onPressed: () => setState(() => _shown += SuggestedSongs.count),
                icon: const Icon(Icons.expand_more_rounded),
                label: const Text('Show more'),
              ),
            ),
        ],
      ),
    );
  }
}

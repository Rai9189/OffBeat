import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/layout.dart';
import '../core/utils/song_filter.dart';
import '../providers/database_provider.dart';
import '../providers/library_provider.dart';
import '../widgets/collection_header.dart';
import '../widgets/empty_state.dart';
import '../widgets/song_list.dart';
import '../widgets/sort_sheet.dart';
import '../widgets/suggested_songs.dart';

class FavoritesScreen extends ConsumerWidget {
  const FavoritesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final favorites = ref.watch(favoriteSongsProvider);
    // Shared with the Library, so the songs are in the same order in both.
    final sort = ref.watch(librarySortProvider);

    // The cover of the first favorite that has one, like a playlist's.
    final cover = favorites
        .where((song) => song.coverPath != null)
        .firstOrNull
        ?.coverPath;

    return CollectionPage(
      title: 'Favorites',
      alwaysShowTitle: favorites.isEmpty,
      // Nothing to sort yet.
      actions: [
        if (favorites.isNotEmpty)
          // Labelled on the laptop, where the table's headers sort too.
          if (context.isWideLayout)
            TextButton.icon(
              onPressed: () => showSortSheet(context),
              icon: const Icon(Icons.swap_vert_rounded),
              label: const Text('More sorting'),
            )
          else
            IconButton(
              tooltip: 'Sort',
              icon: const Icon(Icons.swap_vert_rounded),
              onPressed: () => showSortSheet(context),
            ),
      ],
      body: (scroll) => SongList(
        controller: scroll,
        songs: favorites,
        from: 'Favorites',
        showPlayAll: false,
        header: favorites.isEmpty
            ? null
            : CollectionHeader(
                coverPath: cover,
                title: 'Favorites',
                meta: songsAndLength(favorites),
                songs: favorites,
              ),
        // A few favorites leave most of the page empty: songs to add.
        footer: favorites.isEmpty || favorites.length >= 10
            ? null
            : SuggestedSongs(
                inList: {for (final song in favorites) song.path},
                addTooltip: 'Add to favorites',
                // The heart beside it does the same; a plus reads as "add".
                addIcon: Icons.add_rounded,
                showAlbum: showAlbumColumn(favorites),
                showPlays: favorites.any((song) => song.playCount > 0),
                onAdd: (song) => ref
                    .read(songRepositoryProvider)
                    .setFavorite(song.path, true),
              ),
        empty: const EmptyState(
          icon: Icons.favorite_border_rounded,
          title: 'No favorites yet',
          hint: 'Tap the heart next to a song to add it here.',
        ),
        letterOf: sort.by.isText ? (song) => sortLetter(song, sort)! : null,
        // Laptop table: a column header orders by it, again reverses.
        sort: sort,
        onSort: (by) => ref
            .read(librarySortProvider.notifier)
            .set(
              sort.by == by
                  ? sort.copyWith(reversed: !sort.reversed)
                  : sort.copyWith(by: by, reversed: false),
            ),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/utils/song_filter.dart';
import '../providers/library_provider.dart';
import '../widgets/collection_header.dart';
import '../widgets/empty_state.dart';
import '../widgets/song_list.dart';
import '../widgets/sort_sheet.dart';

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

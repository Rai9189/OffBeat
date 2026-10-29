import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/utils/song_filter.dart';
import '../providers/library_provider.dart';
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

    return Scaffold(
      body: SongList(
        title: 'Favorites',
        songs: favorites,
        empty: const EmptyState(
          icon: Icons.favorite_border_rounded,
          title: 'No favorites yet',
          hint: 'Tap the heart next to a song to add it here.',
        ),
        letterOf: sort.by.isText ? (song) => sortLetter(song, sort)! : null,
        listActions: [
          IconButton(
            tooltip: 'Sort',
            icon: const Icon(Icons.sort_rounded),
            onPressed: () => showSortSheet(context),
          ),
        ],
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/library_provider.dart';
import '../widgets/song_list.dart';

class FavoritesScreen extends ConsumerWidget {
  const FavoritesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final favorites = ref.watch(favoriteSongsProvider);

    return Scaffold(
      body: SongList(
        title: 'Favorites',
        songs: favorites,
        emptyText: 'Tap the heart next to a song to add it here.',
      ),
    );
  }
}

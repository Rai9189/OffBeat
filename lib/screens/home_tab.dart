import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme.dart';
import '../providers/browse_provider.dart';
import '../providers/library_provider.dart';
import '../providers/online_provider.dart';
import '../providers/replay_provider.dart';
import '../widgets/glass.dart';
import '../widgets/shelf.dart';
import 'album_screen.dart';
import 'library_screen.dart';
import 'online_search_screen.dart';
import 'replay_screen.dart';

/// The first tab: what you played lately and most, what's new, and your
/// albums and artists, each on a shelf that scrolls sideways.
class HomeTab extends ConsumerWidget {
  const HomeTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasSongs = (ref.watch(songsProvider).value ?? const []).isNotEmpty;
    final recent = ref.watch(recentlyPlayedProvider);
    final most = ref.watch(mostPlayedProvider);
    final added = ref.watch(recentlyAddedProvider);
    final albums = ref.watch(albumsProvider);
    final artists = ref.watch(artistsProvider);

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: const Text('Home'),
        backgroundColor: Colors.transparent,
        flexibleSpace: const Glass(),
      ),
      // The first run starts here, with the same way in as the Library.
      body: !hasSongs
          ? EmptyLibrary(isScanning: ref.watch(libraryProvider).isScanning)
          : ListView(
              children: [
                if (ref.watch(onlineProvider)) const _OnlineSearchBar(),
                // This month and this year, once something has been played.
                if (ref.watch(replayProvider(ReplayPeriod.month)) != null)
                  const Padding(
                    padding: EdgeInsets.fromLTRB(16, 12, 16, 0),
                    child: Row(
                      children: [
                        Expanded(child: ReplayCard(period: ReplayPeriod.month)),
                        SizedBox(width: 12),
                        Expanded(child: ReplayCard(period: ReplayPeriod.year)),
                      ],
                    ),
                  ),
                if (recent.isNotEmpty)
                  Shelf(
                    title: 'Recently played',
                    cardSize: 140,
                    itemCount: recent.length,
                    itemBuilder: (_, i) => SongCard(songs: recent, index: i),
                  ),
                if (most.isNotEmpty)
                  Shelf(
                    title: 'Most played',
                    cardSize: 140,
                    itemCount: most.length,
                    itemBuilder: (_, i) => SongCard(songs: most, index: i),
                  ),
                Shelf(
                  title: 'Recently added',
                  cardSize: 140,
                  itemCount: added.length,
                  itemBuilder: (_, i) => SongCard(songs: added, index: i),
                ),
                if (albums.isNotEmpty)
                  Shelf(
                    title: 'Albums',
                    cardSize: 140,
                    itemCount: albums.length.clamp(0, 20),
                    itemBuilder: (_, i) => AlbumCard(album: albums[i]),
                    onSeeAll: () =>
                        Navigator.of(context).push(AlbumsScreen.route()),
                  ),
                if (artists.isNotEmpty)
                  Shelf(
                    title: 'Artists',
                    cardSize: 120,
                    lines: 1,
                    itemCount: artists.length.clamp(0, 20),
                    itemBuilder: (_, i) => ArtistCard(artist: artists[i]),
                    onSeeAll: () =>
                        Navigator.of(context).push(ArtistsScreen.route()),
                  ),
                const SizedBox(height: 16),
              ],
            ),
    );
  }
}

/// Looks like a search field; opens YouTube search. Only while online.
class _OnlineSearchBar extends StatelessWidget {
  const _OnlineSearchBar();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Material(
        color: context.colors.surfaceContainer,
        borderRadius: BorderRadius.circular(Radii.pill),
        child: InkWell(
          borderRadius: BorderRadius.circular(Radii.pill),
          onTap: () => Navigator.of(context).push(OnlineSearchScreen.route()),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                Icon(
                  Icons.search_rounded,
                  color: context.colors.onSurfaceVariant,
                ),
                const SizedBox(width: 12),
                Text(
                  'Search YouTube',
                  style: TextStyle(color: context.colors.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

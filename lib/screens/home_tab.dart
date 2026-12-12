import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/browse_provider.dart';
import '../providers/library_provider.dart';
import '../providers/replay_provider.dart';
import '../widgets/glass.dart';
import '../widgets/shelf.dart';
import 'album_screen.dart';
import 'library_screen.dart';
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
          : Stack(
              children: [
                ListView(
                  children: [
                    // This month and this year, once something has been played.
                    if (ref.watch(replayProvider(ReplayPeriod.month)) != null)
                      const Padding(
                        padding: EdgeInsets.fromLTRB(16, 12, 16, 0),
                        child: Row(
                          children: [
                            Expanded(
                              child: ReplayCard(period: ReplayPeriod.month),
                            ),
                            SizedBox(width: 12),
                            Expanded(
                              child: ReplayCard(period: ReplayPeriod.year),
                            ),
                          ],
                        ),
                      ),
                    if (recent.isNotEmpty)
                      Shelf(
                        title: 'Recently played',
                        cardSize: 140,
                        itemCount: recent.length,
                        itemBuilder: (_, i) => SongCard(
                          songs: recent,
                          index: i,
                          from: 'Recently played',
                        ),
                      ),
                    if (most.isNotEmpty)
                      Shelf(
                        title: 'Most played',
                        cardSize: 140,
                        itemCount: most.length,
                        itemBuilder: (_, i) => SongCard(
                          songs: most,
                          index: i,
                          from: 'Most played',
                        ),
                      ),
                    Shelf(
                      title: 'Recently added',
                      cardSize: 140,
                      itemCount: added.length,
                      itemBuilder: (_, i) => SongCard(
                        songs: added,
                        index: i,
                        from: 'Recently added',
                      ),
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
                // Under the bar (the list's top padding is the bar's height).
                Positioned(
                  top: MediaQuery.paddingOf(context).top,
                  left: 0,
                  right: 0,
                  child: const GlassBarFade(),
                ),
              ],
            ),
    );
  }
}

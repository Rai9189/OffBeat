import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:path/path.dart' as p;

import '../providers/browse_provider.dart';
import '../providers/library_provider.dart';
import '../widgets/collection_header.dart';
import '../widgets/empty_state.dart';
import '../widgets/glass.dart';
import '../widgets/shelf.dart';
import '../widgets/song_list.dart';

/// One album: big cover over its blurred colors, then its songs numbered.
class AlbumScreen extends ConsumerWidget {
  const AlbumScreen({super.key, required this.name});

  final String name;

  static Route<void> route(String name) =>
      MaterialPageRoute(builder: (_) => AlbumScreen(name: name));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final album = ref
        .watch(albumsProvider)
        .where((a) => a.name.toLowerCase() == name.toLowerCase())
        .firstOrNull;
    if (album == null) return const _Gone();
    final various = album.artist == 'Various artists';

    return CollectionPage(
      title: album.name,
      body: (scroll) => SongList(
        controller: scroll,
        songs: album.songs,
        from: album.name,
        showPlayAll: false,
        numbered: true,
        header: CollectionHeader(
          coverPath: album.coverPath,
          title: album.name,
          subtitle: album.artist,
          onSubtitle: various
              ? null
              : () =>
                    Navigator.of(context)
                        .push(ArtistScreen.route(album.artist)),
          meta: [
            'Album',
            ?album.year?.toString(),
            songsAndLength(album.songs),
          ].join(' · '),
          songs: album.songs,
        ),
      ),
    );
  }
}

/// One artist: round picture, their albums on a shelf, then all their songs.
class ArtistScreen extends ConsumerWidget {
  const ArtistScreen({super.key, required this.name});

  final String name;

  static Route<void> route(String name) =>
      MaterialPageRoute(builder: (_) => ArtistScreen(name: name));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final artist = ref
        .watch(artistsProvider)
        .where((a) => a.name == name)
        .firstOrNull;
    if (artist == null) return const _Gone();
    final albums = [
      for (final album in ref.watch(albumsProvider))
        if (album.songs.any((song) => song.artist == name)) album,
    ];

    return CollectionPage(
      title: artist.name,
      body: (scroll) => SongList(
        controller: scroll,
        songs: artist.songs,
        from: artist.name,
        showPlayAll: false,
        header: Column(
          children: [
            CollectionHeader(
              coverPath: artist.coverPath,
              title: artist.name,
              meta: [
                'Artist',
                if (albums.isNotEmpty)
                  '${albums.length} ${albums.length == 1 ? 'album' : 'albums'}',
                songsAndLength(artist.songs),
              ].join(' · '),
              songs: artist.songs,
              round: true,
            ),
            if (albums.isNotEmpty)
              Shelf(
                title: 'Albums',
                cardSize: 140,
                itemCount: albums.length,
                itemBuilder: (_, i) => AlbumCard(album: albums[i]),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}

/// Every album, as a grid of covers.
class AlbumsScreen extends ConsumerWidget {
  const AlbumsScreen({super.key});

  static Route<void> route() =>
      MaterialPageRoute(builder: (_) => const AlbumsScreen());

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final albums = ref.watch(albumsProvider);
    return _Grid(
      title: 'Albums',
      itemCount: albums.length,
      maxCardWidth: 180,
      itemBuilder: (size, i) => AlbumCard(album: albums[i], size: size),
    );
  }
}

/// Every artist, as a grid of round pictures.
class ArtistsScreen extends ConsumerWidget {
  const ArtistsScreen({super.key});

  static Route<void> route() =>
      MaterialPageRoute(builder: (_) => const ArtistsScreen());

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final artists = ref.watch(artistsProvider);
    return _Grid(
      title: 'Artists',
      itemCount: artists.length,
      maxCardWidth: 150,
      lines: 1,
      itemBuilder: (size, i) => ArtistCard(artist: artists[i], size: size),
    );
  }
}

class _Grid extends StatelessWidget {
  const _Grid({
    required this.title,
    required this.itemCount,
    required this.maxCardWidth,
    required this.itemBuilder,
    this.lines = 2,
  });

  final String title;
  final int itemCount;
  final double maxCardWidth;
  final int lines;
  final Widget Function(double size, int index) itemBuilder;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            pinned: true,
            title: Text(title),
            backgroundColor: Colors.transparent,
            flexibleSpace: const Glass(),
          ),
          CoverGrid(
            itemCount: itemCount,
            maxCardWidth: maxCardWidth,
            lines: lines,
            itemBuilder: itemBuilder,
          ),
          SliverToBoxAdapter(
            child: SizedBox(height: MediaQuery.paddingOf(context).bottom + 16),
          ),
        ],
      ),
    );
  }
}

/// Album or artist cards in as many columns as fit, as a sliver.
class CoverGrid extends StatelessWidget {
  const CoverGrid({
    super.key,
    required this.itemCount,
    required this.maxCardWidth,
    required this.itemBuilder,
    this.lines = 2,
    this.titleLines = 1,
  });

  final int itemCount;
  final double maxCardWidth;

  /// Lines of text under each card.
  final int lines;

  /// Lines the card's title may take.
  final int titleLines;
  final Widget Function(double size, int index) itemBuilder;

  @override
  Widget build(BuildContext context) {
    return SliverLayoutBuilder(
      builder: (context, constraints) {
        const gap = 12.0;
        final width = constraints.crossAxisExtent;
        final columns = ((width - 32 + gap) / (maxCardWidth + gap))
            .ceil()
            .clamp(2, 12);
        final size = (width - 32 - gap * (columns - 1)) / columns;
        return SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          sliver: SliverGrid.builder(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              crossAxisSpacing: gap,
              mainAxisSpacing: 16,
              // Cover plus its text, at the phone's text size.
              childAspectRatio:
                  size /
                  (size +
                      cardTextHeight(context, lines, titleLines: titleLines)),
            ),
            itemCount: itemCount,
            itemBuilder: (_, i) => itemBuilder(size, i),
          ),
        );
      },
    );
  }
}

/// The songs in one folder, in the Library's order.
class FolderScreen extends ConsumerWidget {
  const FolderScreen({super.key, required this.path});

  final String path;

  static Route<void> route(String path) =>
      MaterialPageRoute(builder: (_) => FolderScreen(path: path));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final songs = [
      for (final song in ref.watch(visibleSongsProvider))
        if (p.dirname(song.path) == path) song,
    ];
    return Scaffold(
      body: SongList(
        title: p.basename(path),
        songs: songs,
        countLabel: songsAndLength(songs),
        empty: const EmptyState(
          icon: Icons.folder_off_outlined,
          title: 'No songs here',
          hint: 'Its songs were hidden, moved or deleted.',
        ),
      ),
    );
  }
}

/// The album or artist is no longer in the library (hidden, renamed).
class _Gone extends StatelessWidget {
  const _Gone();

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(),
    body: const EmptyState(
      icon: Icons.search_off_rounded,
      title: 'Not in your library',
      hint: 'Its songs were hidden, deleted or retagged.',
    ),
  );
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme.dart';
import '../providers/browse_provider.dart';
import '../widgets/cover_art.dart';
import '../widgets/cover_backdrop.dart';
import '../widgets/empty_state.dart';
import '../widgets/glass.dart';
import '../widgets/shelf.dart';
import '../widgets/song_list.dart';

/// One album: big cover over its blurred colors, then the songs.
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

    return Scaffold(
      body: SongList(
        title: album.name,
        songs: album.songs,
        header: _Header(
          coverPath: album.coverPath,
          title: album.name,
          subtitle: [album.artist, ?album.year?.toString()].join(' · '),
          onSubtitle: album.artist == 'Various artists'
              ? null
              : () =>
                    Navigator.of(context)
                        .push(ArtistScreen.route(album.artist)),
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

    return Scaffold(
      body: SongList(
        title: artist.name,
        songs: artist.songs,
        header: Column(
          children: [
            _Header(
              coverPath: artist.coverPath,
              title: artist.name,
              subtitle: [
                '${artist.songs.length} '
                    '${artist.songs.length == 1 ? 'song' : 'songs'}',
                if (albums.isNotEmpty)
                  '${albums.length} ${albums.length == 1 ? 'album' : 'albums'}',
              ].join(' · '),
              round: true,
            ),
            if (albums.isNotEmpty)
              Shelf(
                title: 'Albums',
                cardSize: 140,
                itemCount: albums.length,
                itemBuilder: (_, i) => AlbumCard(album: albums[i]),
              ),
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

  /// Lines of text under each card.
  final int lines;
  final Widget Function(double size, int index) itemBuilder;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: Text(title),
        backgroundColor: Colors.transparent,
        flexibleSpace: const Glass(),
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          const gap = 12.0;
          final columns =
              ((constraints.maxWidth - 32 + gap) / (maxCardWidth + gap))
                  .ceil()
                  .clamp(2, 8);
          final size =
              (constraints.maxWidth - 32 - gap * (columns - 1)) / columns;
          final padding = MediaQuery.paddingOf(context);
          return GridView.builder(
            padding: EdgeInsets.fromLTRB(
              16,
              padding.top + 8,
              16,
              padding.bottom + 16,
            ),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              crossAxisSpacing: gap,
              mainAxisSpacing: 16,
              // Cover plus its text, at the phone's text size.
              childAspectRatio: size / (size + cardTextHeight(context, lines)),
            ),
            itemCount: itemCount,
            itemBuilder: (_, i) => itemBuilder(size, i),
          );
        },
      ),
    );
  }
}

/// Cover (or round artist picture), name and a line under it, over the
/// cover's own colors blurred.
class _Header extends StatelessWidget {
  const _Header({
    required this.coverPath,
    required this.title,
    required this.subtitle,
    this.onSubtitle,
    this.round = false,
  });

  final String? coverPath;
  final String title;
  final String subtitle;

  /// Opens the artist, when the subtitle names one.
  final VoidCallback? onSubtitle;
  final bool round;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final cover = CoverArt(
      coverPath: coverPath,
      title: title,
      size: 200,
      borderRadius: round ? 100 : Radii.large,
    );
    return Stack(
      children: [
        Positioned.fill(child: CoverBackdrop(coverPath: coverPath)),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
          child: Center(
            child: Column(
              children: [
                cover,
                const SizedBox(height: 16),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.headlineSmall,
                ),
                const SizedBox(height: 4),
                InkWell(
                  borderRadius: BorderRadius.circular(Radii.small),
                  onTap: onSubtitle,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    child: Text(
                      subtitle,
                      textAlign: TextAlign.center,
                      style: textTheme.titleSmall?.copyWith(
                        color: onSubtitle == null
                            ? context.colors.onSurfaceVariant
                            : context.colors.primary,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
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

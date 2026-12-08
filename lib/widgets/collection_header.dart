import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/layout.dart';
import '../core/theme.dart';
import '../models/song.dart';
import 'cover_art.dart';
import 'cover_backdrop.dart';
import 'glass.dart';
import 'mesh_backdrop.dart';
import 'song_list.dart';

/// "2 songs, 7 min": how much music a list holds.
String songsAndLength(List<Song> songs) {
  final minutes = songs
      .fold(
        Duration.zero,
        (sum, song) => sum + (song.duration ?? Duration.zero),
      )
      .inMinutes;
  final count = '${songs.length} ${songs.length == 1 ? 'song' : 'songs'}';
  if (minutes == 0) return count;
  final hours = minutes ~/ 60;
  return '$count, ${hours > 0 ? '$hours h ${minutes % 60} min' : '$minutes min'}';
}

/// The top of an album, artist or playlist page: the cover's own colors
/// blurred behind it, the cover, the name, who it's by (a link), a short
/// line of facts and the Play and Shuffle buttons. The same on all three.
class CollectionHeader extends StatelessWidget {
  const CollectionHeader({
    super.key,
    required this.coverPath,
    required this.title,
    required this.meta,
    required this.songs,
    this.subtitle,
    this.onSubtitle,
    this.round = false,
  });

  final String? coverPath;
  final String title;

  /// Who made it, in the accent; tapping it opens the artist.
  final String? subtitle;
  final VoidCallback? onSubtitle;

  /// "Album · 2013 · 2 songs, 7 min".
  final String meta;
  final List<Song> songs;

  /// A round picture, for artists.
  final bool round;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final top = MediaQuery.paddingOf(context).top + kToolbarHeight;
    final wide = context.isWideLayout;
    final side = wide
        ? 200.0
        : (MediaQuery.sizeOf(context).width * 0.55).clamp(120.0, 240.0);
    final cover = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(round ? side : Radii.large),
        boxShadow: const [BoxShadow(color: Color(0x59000000), blurRadius: 28)],
      ),
      child: CoverArt(
        coverPath: coverPath,
        title: title,
        size: side,
        borderRadius: round ? side / 2 : Radii.large,
      ),
    );
    final byLine = subtitle == null
        ? null
        : InkWell(
            borderRadius: BorderRadius.circular(Radii.small),
            onTap: onSubtitle,
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: wide ? 0 : 8,
                vertical: 2,
              ),
              child: Text(
                subtitle!,
                textAlign: wide ? TextAlign.start : TextAlign.center,
                style: textTheme.titleSmall?.copyWith(color: colors.primary),
              ),
            ),
          );
    // Laptop: the cover on the left and the details beside it, so the songs
    // start high on the page instead of below a tall centered block.
    final Widget content = wide
        ? Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              cover,
              const SizedBox(width: 28),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    ?byLine,
                    const SizedBox(height: 4),
                    Text(
                      meta,
                      style: textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 16),
                    PlayShuffleButtons(
                      songs: songs,
                      from: title,
                      alignStart: true,
                    ),
                  ],
                ),
              ),
            ],
          )
        : Center(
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
                if (byLine != null) ...[const SizedBox(height: 2), byLine],
                const SizedBox(height: 4),
                Text(
                  meta,
                  textAlign: TextAlign.center,
                  style: textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 16),
                PlayShuffleButtons(songs: songs, from: title),
              ],
            ),
          );
    final padded = Padding(
      // Starts under the (see-through) top bar.
      // Below the see-through top bar (and the status bar on a phone).
      padding: EdgeInsets.fromLTRB(
        wide ? 32 : 24,
        wide ? kToolbarHeight + 8 : top + 8,
        24,
        wide ? 24 : 16,
      ),
      child: content,
    );
    // Laptop: a band in the cover's own color, flat like a record sleeve's
    // print, so each album feels like its own.
    if (wide) {
      return Consumer(
        builder: (context, ref, child) {
          final corners = coverPath == null
              ? null
              : ref.watch(coverCornersProvider(coverPath!)).value;
          final ink = corners == null
              ? sleeveColor(title, null)
              : Color.fromARGB(
                  255,
                  corners
                          .map((c) => (c.r * 255).round())
                          .reduce((a, b) => a + b) ~/
                      4,
                  corners
                          .map((c) => (c.g * 255).round())
                          .reduce((a, b) => a + b) ~/
                      4,
                  corners
                          .map((c) => (c.b * 255).round())
                          .reduce((a, b) => a + b) ~/
                      4,
                );
          // Toned toward the page, so white text always reads on it.
          final band = Color.lerp(colors.surface, ink, 0.42)!;
          return ColoredBox(color: band, child: child);
        },
        child: padded,
      );
    }
    return Stack(
      children: [
        Positioned.fill(child: CoverBackdrop(coverPath: coverPath)),
        // Runs into the page's own background at the bottom, no edge.
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: const [0.6, 1],
                colors: [colors.surface.withValues(alpha: 0), colors.surface],
              ),
            ),
          ),
        ),
        padded,
      ],
    );
  }
}

/// A page with a [CollectionHeader]: the top bar is see-through over the
/// header and turns to glass, with the name in it, once the header has
/// scrolled away, so the name is never shown twice.
class CollectionPage extends StatefulWidget {
  const CollectionPage({
    super.key,
    required this.title,
    required this.body,
    this.actions = const [],
    this.bottom,
    this.alwaysShowTitle = false,
  });

  final String title;

  /// For an empty page, which has no header to carry the title: shows it
  /// in the bar from the start, like the other tabs.
  final bool alwaysShowTitle;

  /// The scrolling content; it must use the given controller.
  final Widget Function(ScrollController scroll) body;
  final List<Widget> actions;

  /// E.g. the mini player.
  final Widget? bottom;

  @override
  State<CollectionPage> createState() => _CollectionPageState();
}

class _CollectionPageState extends State<CollectionPage> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(kToolbarHeight),
        child: ListenableBuilder(
          listenable: _scroll,
          builder: (context, _) {
            final offset = _scroll.hasClients ? _scroll.offset : 0.0;
            final shown = widget.alwaysShowTitle
                ? 1.0
                : ((offset - 180) / 60).clamp(0.0, 1.0);
            return AppBar(
              backgroundColor: Colors.transparent,
              flexibleSpace: Opacity(opacity: shown, child: const Glass()),
              title: Opacity(opacity: shown, child: Text(widget.title)),
              actions: widget.actions,
            );
          },
        ),
      ),
      bottomNavigationBar: widget.bottom,
      body: widget.body(_scroll),
    );
  }
}

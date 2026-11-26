import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../models/song.dart';
import 'cover_art.dart';
import 'cover_backdrop.dart';
import 'glass.dart';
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
    final side = (MediaQuery.sizeOf(context).width * 0.55).clamp(120.0, 240.0);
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
        Padding(
          // Starts under the (see-through) top bar.
          padding: EdgeInsets.fromLTRB(24, top + 8, 24, 16),
          child: Center(
            child: Column(
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(
                      round ? side : Radii.large,
                    ),
                    boxShadow: const [
                      BoxShadow(color: Color(0x59000000), blurRadius: 28),
                    ],
                  ),
                  child: CoverArt(
                    coverPath: coverPath,
                    title: title,
                    size: side,
                    borderRadius: round ? side / 2 : Radii.large,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.headlineSmall,
                ),
                if (subtitle case final subtitle?) ...[
                  const SizedBox(height: 2),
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
                          color: colors.primary,
                        ),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 4),
                Text(
                  meta,
                  textAlign: TextAlign.center,
                  style: textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 16),
                PlayShuffleButtons(songs: songs),
              ],
            ),
          ),
        ),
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

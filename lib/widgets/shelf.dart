import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/layout.dart';
import '../core/theme.dart';
import '../models/song.dart';
import '../providers/browse_provider.dart';
import '../screens/album_screen.dart';
import 'cover_art.dart';
import 'song_actions.dart';
import 'song_list.dart';

/// A titled row of cards that scrolls sideways, with "See all" when there
/// is a page for the whole list. On a computer the row can be dragged with
/// the mouse, and ‹ › buttons move it a screen at a time; the mouse wheel is
/// left to scroll the page, so it never gets stuck on a shelf.
class Shelf extends StatefulWidget {
  const Shelf({
    super.key,
    required this.title,
    required this.cardSize,
    required this.itemCount,
    required this.itemBuilder,
    this.onSeeAll,
    this.lines = 2,
  });

  final String title;

  /// Width and height of the cards' pictures.
  final double cardSize;

  /// Lines of text under each picture: 2 (title and artist) or 1.
  final int lines;
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final VoidCallback? onSeeAll;

  @override
  State<Shelf> createState() => _ShelfState();
}

class _ShelfState extends State<Shelf> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Moves the row by most of its width, keeping one card in view.
  void _page(int direction) {
    final position = _scroll.position;
    _scroll.animateTo(
      (position.pixels + direction * position.viewportDimension * 0.8).clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      ),
      duration: context.motion(const Duration(milliseconds: 350)),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final desktop = switch (defaultTargetPlatform) {
      TargetPlatform.windows ||
      TargetPlatform.macOS ||
      TargetPlatform.linux => true,
      _ => false,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 4, 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  widget.title,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              if (widget.onSeeAll != null)
                TextButton(
                  onPressed: widget.onSeeAll,
                  child: const Text('See all'),
                ),
              if (desktop)
                // Greyed out at either end of the row.
                ListenableBuilder(
                  listenable: _scroll,
                  builder: (context, _) {
                    final position = _scroll.hasClients
                        ? _scroll.position
                        : null;
                    final atStart =
                        position == null ||
                        position.pixels <= position.minScrollExtent;
                    final atEnd =
                        position == null ||
                        !position.hasContentDimensions ||
                        position.pixels >= position.maxScrollExtent;
                    // Every card already in view: nothing to move.
                    if (position != null &&
                        position.hasContentDimensions &&
                        position.maxScrollExtent <= 0) {
                      return const SizedBox(
                        height: 40,
                      ); // Row keeps its height.
                    }
                    return Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: 'Scroll left',
                          icon: const Icon(Icons.chevron_left_rounded),
                          onPressed: atStart ? null : () => _page(-1),
                        ),
                        IconButton(
                          tooltip: 'Scroll right',
                          icon: const Icon(Icons.chevron_right_rounded),
                          onPressed: atEnd ? null : () => _page(1),
                        ),
                      ],
                    );
                  },
                ),
            ],
          ),
        ),
        LayoutBuilder(
          builder: (context, box) {
            // On a laptop the cards grow so a whole number of them fills
            // the width, instead of small cards and empty space on the right.
            var size = widget.cardSize;
            if (desktop && box.maxWidth > wideLayoutWidth - 248) {
              final room = box.maxWidth - 32 + 12;
              final count = (room / (widget.cardSize + 12)).floor();
              if (count > 0) size = room / count - 12;
            }
            return _ShelfSize(
              size: size,
              child: SizedBox(
                // Picture plus its text, so larger text sizes don't cut it off.
                height: size + cardTextHeight(context, widget.lines),
                // A mouse can drag the row too, like a finger.
                // The ‹ › buttons learn the row's length once it is laid out
                // (and again when the window is resized).
                child: NotificationListener<ScrollMetricsNotification>(
                  onNotification: (_) {
                    setState(() {});
                    return false;
                  },
                  child: ScrollConfiguration(
                    behavior: ScrollConfiguration.of(
                      context,
                    ).copyWith(dragDevices: PointerDeviceKind.values.toSet()),
                    // On a laptop the row ends at the page margin, so the
                    // next card doesn't peek in by a few pixels (the ‹ ›
                    // buttons say there's more).
                    child: Padding(
                      padding: EdgeInsets.only(right: desktop ? 16 : 0),
                      child: ListView.separated(
                        controller: _scroll,
                        scrollDirection: Axis.horizontal,
                        padding: EdgeInsets.only(
                          left: 16,
                          right: desktop ? 0 : 16,
                        ),
                        itemCount: widget.itemCount,
                        separatorBuilder: (_, _) => const SizedBox(width: 12),
                        itemBuilder: widget.itemBuilder,
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

/// The card size a [Shelf] worked out for its width; its cards use it over
/// their own.
class _ShelfSize extends InheritedWidget {
  const _ShelfSize({required this.size, required super.child});

  final double size;

  static double? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_ShelfSize>()?.size;

  @override
  bool updateShouldNotify(_ShelfSize old) => old.size != size;
}

/// Height of the text under a card's picture (gap included) at the
/// phone's text size: 2 lines for title and artist, 1 for just a name.
double cardTextHeight(BuildContext context, int lines, {int titleLines = 1}) {
  final text = Theme.of(context).textTheme;
  final scaler = MediaQuery.textScalerOf(context);
  double line(TextStyle? style) =>
      scaler.scale(style?.fontSize ?? 14) * (style?.height ?? 1.4);
  return 8 +
      line(text.titleSmall) * titleLines +
      (lines > 1 ? line(text.bodySmall) : 0) +
      2;
}

/// Cover with two lines under it; the shape every card on Home shares.
class _Card extends StatelessWidget {
  const _Card({
    required this.coverPath,
    required this.title,
    required this.subtitle,
    this.titleLines = 1,
    required this.onTap,
    this.round = false,
    this.size = 140,
    this.onMenu,
  });

  final String? coverPath;
  final String title;
  final String? subtitle;
  final int titleLines;
  final VoidCallback onTap;

  /// A round picture, for artists.
  final bool round;
  final double size;

  /// Opens the song's ⋮ menu: long press, or right click.
  final void Function(Offset? at)? onMenu;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final size = _ShelfSize.maybeOf(context) ?? this.size;
    return SizedBox(
      width: size,
      child: GestureDetector(
        // Else screen readers find a second, nameless button here.
        excludeFromSemantics: true,
        onSecondaryTapUp: onMenu == null
            ? null
            : (details) => onMenu!(details.globalPosition),
        child: InkWell(
          borderRadius: BorderRadius.circular(Radii.medium),
          onTap: onTap,
          onLongPress: onMenu == null ? null : () => onMenu!(null),
          child: Column(
            crossAxisAlignment: round
                ? CrossAxisAlignment.center
                : CrossAxisAlignment.start,
            children: [
              _HoverLift(
                child: round
                    ? CoverArt(
                        coverPath: coverPath,
                        title: title,
                        size: size,
                        borderRadius: size / 2,
                      )
                    : CoverArt(
                        coverPath: coverPath,
                        title: title,
                        artist: subtitle,
                        size: size,
                        borderRadius: Radii.medium,
                      ),
              ),
              const SizedBox(height: 8),
              Text(
                title,
                maxLines: titleLines,
                overflow: TextOverflow.ellipsis,
                textAlign: round ? TextAlign.center : TextAlign.start,
                style: textTheme.titleSmall,
              ),
              if (subtitle case final subtitle?)
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.bodySmall?.copyWith(
                    color: context.colors.onSurfaceVariant,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A song on a shelf: a tap plays the shelf from it.
class SongCard extends ConsumerWidget {
  const SongCard({
    super.key,
    required this.songs,
    required this.index,
    this.from,
  });

  final List<Song> songs;
  final int index;

  /// The shelf's name, for Now Playing.
  final String? from;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final song = songs[index];
    return _Card(
      coverPath: song.coverPath,
      title: song.title,
      subtitle: song.artistLine,
      onTap: () => playSongs(context, ref, songs, index, from: from),
      onMenu: (at) => showSongActions(context, ref, song, at: at),
    );
  }
}

class AlbumCard extends StatelessWidget {
  const AlbumCard({super.key, required this.album, this.size = 140});

  final Album album;
  final double size;

  @override
  Widget build(BuildContext context) => _Card(
    coverPath: album.coverPath,
    title: album.name,
    subtitle: album.artist,
    size: size,
    onTap: () => Navigator.of(context).push(AlbumScreen.route(album.name)),
  );
}

class ArtistCard extends StatelessWidget {
  const ArtistCard({
    super.key,
    required this.artist,
    this.size = 120,
    this.titleLines = 1,
  });

  final Artist artist;
  final double size;

  /// Lines for the name; a grid has room for two, so long names show.
  final int titleLines;

  @override
  Widget build(BuildContext context) => _Card(
    coverPath: artist.coverPath,
    title: artist.name,
    subtitle: null,
    round: true,
    size: size,
    titleLines: titleLines,
    onTap: () => Navigator.of(context).push(ArtistScreen.route(artist.name)),
  );
}

/// Grows [child] a little while the mouse is over it, so a card answers
/// the pointer before it's clicked.
class _HoverLift extends StatefulWidget {
  const _HoverLift({required this.child});

  final Widget child;

  @override
  State<_HoverLift> createState() => _HoverLiftState();
}

class _HoverLiftState extends State<_HoverLift> {
  var _over = false;

  @override
  Widget build(BuildContext context) => MouseRegion(
    onEnter: (_) => setState(() => _over = true),
    onExit: (_) => setState(() => _over = false),
    child: AnimatedScale(
      scale: _over ? 1.04 : 1,
      duration: context.motion(const Duration(milliseconds: 180)),
      curve: Curves.easeOutCubic,
      child: widget.child,
    ),
  );
}

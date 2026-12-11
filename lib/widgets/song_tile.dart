import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../core/utils/format_duration.dart';
import '../models/song.dart';
import 'cover_art.dart';
import 'equalizer_indicator.dart';
import 'search_highlight.dart';

/// One row in a song list: cover, title, artist, duration and a small heart
/// for favorites (they are added and removed from the ⋮ menu).
/// The song that is playing is highlighted in the accent color.
class SongTile extends StatelessWidget {
  const SongTile({
    super.key,
    required this.song,
    this.isCurrent = false,
    this.isPlaying = false,
    this.onTap,
    this.onLongPress,
    this.trailing,
    this.number,
    this.checked,
  });

  final Song song;

  /// While selecting: a round tick left of the cover, like a photo gallery.
  final bool? checked;

  /// A track number in place of the cover, on album pages.
  final int? number;
  final bool isCurrent;

  /// Whether the current song is playing (animates the equalizer).
  final bool isPlaying;

  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// Extra widget at the end, e.g. a drag handle in playlists.
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final duration = song.duration;
    final Widget leading = number == null
        ? CoverArt(
            coverPath: song.coverPath,
            title: song.title,
            artist: song.artist,
            size: 52,
            borderRadius: Radii.small,
          )
        : SizedBox(
            width: 28,
            child: Text(
              '$number',
              textAlign: TextAlign.right,
              style: TextStyle(
                color: isCurrent
                    ? context.colors.primary
                    : context.colors.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          );

    return ListTile(
      selected: isCurrent,
      selectedColor: context.colors.primary,
      onTap: onTap,
      onLongPress: onLongPress,
      contentPadding: const EdgeInsets.only(left: 16, right: 4),
      // Taller than the theme's 48 so covers get room between songs.
      minTileHeight: 72,
      leading: checked == null
          ? leading
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SelectCheck(checked: checked!),
                const SizedBox(width: 12),
                leading,
              ],
            ),
      title: SongTitle(song: song),
      subtitle: Text.rich(
        TextSpan(
          children: [
            highlightedSpan(context, song.artistLine),
            if (duration != null)
              TextSpan(text: ' · ${formatDuration(duration)}'),
          ],
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: context.colors.onSurfaceVariant),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (isCurrent)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: EqualizerIndicator(animating: isPlaying),
            ),
          if (song.isFavorite)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: Icon(
                Icons.favorite_rounded,
                size: 16,
                color: context.colors.primary,
                semanticLabel: 'Favorite',
              ),
            ),
          ?trailing,
        ],
      ),
    );
  }
}

/// A round tick for selecting songs: an empty ring, or filled with the
/// accent and a check.
class SelectCheck extends StatelessWidget {
  const SelectCheck({super.key, required this.checked});

  final bool checked;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Semantics(
      checked: checked,
      child: AnimatedContainer(
        duration: context.motion(const Duration(milliseconds: 120)),
        width: 22,
        height: 22,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: checked ? colors.primary : Colors.transparent,
          border: Border.all(
            color: checked ? colors.primary : colors.onSurfaceVariant,
            width: 2,
          ),
        ),
        child: checked
            ? Icon(Icons.check_rounded, size: 15, color: colors.onPrimary)
            : null,
      ),
    );
  }
}

/// A song's title in bold with its version after it, quieter, so the title
/// still leads. The same in lists, the mini player and the song menu.
class SongTitle extends StatelessWidget {
  const SongTitle({super.key, required this.song, this.maxLines = 1});

  final Song song;

  /// 2 where there is room to read a long title whole, like the ⋮ menu.
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    return Text.rich(
      TextSpan(
        children: [
          highlightedSpan(context, song.title),
          if (song.version case final version?)
            TextSpan(
              text: '  $version',
              style: TextStyle(
                fontWeight: FontWeight.w400,
                color: context.colors.onSurfaceVariant,
              ),
            ),
        ],
      ),
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
    );
  }
}

/// Widths of the laptop table's fixed columns, shared by its header.
abstract final class SongTableColumns {
  static const number = 32.0;
  static const added = 112.0;
  static const plays = 56.0;
  static const time = 56.0;
  static const heart = 40.0;

  /// The cover beside each title: small, so a laptop lists many songs.
  static const cover = 36.0;

  /// How the room left is shared: a little more for the title than the
  /// artist (and the album), so neither leaves a wide gap before the next.
  static int titleFlex({required bool album}) => album ? 4 : 11;
  static int textFlex({required bool album}) => album ? 3 : 9;
}

/// A song as one line of the laptop's table: number, cover and title,
/// artist, album, added date, plays and length, the way desktop music apps
/// list songs.
class SongTableRow extends StatefulWidget {
  const SongTableRow({
    super.key,
    required this.song,
    this.index = 0,
    this.isCurrent = false,
    this.isPlaying = false,
    this.onTap,
    this.onLongPress,
    this.trailing,
    this.showPlays = true,
    this.showAlbum = true,
    this.onFavorite,
    this.trailingOnHover = false,
    this.trailingWidth = 48,
  });

  final Song song;
  final int index;
  final bool isCurrent;
  final bool isPlaying;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final Widget? trailing;

  /// The Plays column; left out of a list nobody has played from yet.
  final bool showPlays;

  /// The Album column; left out when too few songs in the list have one.
  final bool showAlbum;

  /// Turns the heart on or off; the heart shows under the mouse.
  final VoidCallback? onFavorite;

  /// [trailing] (the ⋮ button) only under the mouse, so the table isn't a
  /// column of dots; false keeps it, e.g. a tick while selecting.
  final bool trailingOnHover;

  /// The room [trailing] gets, the same as the header leaves for it, so
  /// the columns line up with their names.
  final double trailingWidth;

  @override
  State<SongTableRow> createState() => _SongTableRowState();
}

class _SongTableRowState extends State<SongTableRow> {
  var _hovered = false;

  @override
  Widget build(BuildContext context) {
    final muted = context.colors.onSurfaceVariant;
    final numbers = TextStyle(
      color: muted,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final duration = widget.song.duration;
    final colors = context.colors;
    // A rounded band per row: lit while the mouse is over it, tinted for
    // the song that's playing.
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
      child: Material(
        color: widget.isCurrent
            ? colors.primary.withValues(alpha: 0.10)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(Radii.small),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: widget.onTap,
          onLongPress: widget.onLongPress,
          onHover: (over) => setState(() => _hovered = over),
          hoverColor: colors.onSurface.withValues(alpha: 0.06),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 5, 0, 5),
            child: Row(
              children: [
                SizedBox(
                  width: SongTableColumns.number,
                  child: Align(
                    alignment: Alignment.center,
                    child: widget.isCurrent
                        ? EqualizerIndicator(animating: widget.isPlaying)
                        // Under the mouse the number turns into what a click
                        // does.
                        : _hovered
                        ? Icon(
                            Icons.play_arrow_rounded,
                            size: 20,
                            color: colors.onSurface,
                          )
                        : Text('${widget.index + 1}', style: numbers),
                  ),
                ),
                const SizedBox(width: 16),
                CoverArt(
                  coverPath: widget.song.coverPath,
                  title: widget.song.title,
                  artist: widget.song.artist,
                  size: SongTableColumns.cover,
                  borderRadius: Radii.small,
                ),
                const SizedBox(width: 12),
                // One line per song: the title here, the artist in its own
                // column, so a laptop shows many songs at once.
                Expanded(
                  flex: SongTableColumns.titleFlex(album: widget.showAlbum),
                  child: DefaultTextStyle.merge(
                    style: TextStyle(
                      color: widget.isCurrent ? context.colors.primary : null,
                    ),
                    child: SongTitle(song: widget.song),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  flex: SongTableColumns.textFlex(album: widget.showAlbum),
                  child: Text.rich(
                    widget.song.artist == Song.unknownArtist
                        ? const TextSpan(text: '—')
                        : highlightedSpan(context, widget.song.artistLine),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    // The title's size, so the two read as one line.
                    style: TextStyle(color: muted, fontSize: 14),
                  ),
                ),
                if (widget.showAlbum) ...[
                  const SizedBox(width: 16),
                  Expanded(
                    flex: SongTableColumns.textFlex(album: widget.showAlbum),
                    child: Text.rich(
                      (widget.song.album?.trim().isEmpty ?? true)
                          ? const TextSpan(text: '—')
                          : highlightedSpan(context, widget.song.album!),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: muted, fontSize: 14),
                    ),
                  ),
                ],
                const SizedBox(width: 16),
                SizedBox(
                  width: SongTableColumns.added,
                  child: Text(
                    widget.song.addedAt == null
                        ? ''
                        : shortDate(widget.song.addedAt!),
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    style: numbers,
                  ),
                ),
                if (widget.showPlays)
                  SizedBox(
                    width: SongTableColumns.plays,
                    child: Text(
                      // A dash, not a gap, so the column doesn't look broken.
                      widget.song.playCount > 0
                          ? '${widget.song.playCount}'
                          : '—',
                      textAlign: TextAlign.center,
                      style: numbers,
                    ),
                  ),
                SizedBox(
                  width: SongTableColumns.time,
                  child: Text(
                    duration == null ? '' : formatDuration(duration),
                    textAlign: TextAlign.center,
                    style: numbers,
                  ),
                ),
                // Every song's heart, one click from marking it: a quiet
                // outline, lit when it's a favorite.
                SizedBox(
                  width: SongTableColumns.heart,
                  child: IconButton(
                    tooltip: widget.song.isFavorite
                        ? 'Remove from favorites'
                        : 'Add to favorites',
                    iconSize: 18,
                    visualDensity: VisualDensity.compact,
                    onPressed: widget.onFavorite,
                    icon: Icon(
                      widget.song.isFavorite
                          ? Icons.favorite_rounded
                          : Icons.favorite_border_rounded,
                      color: widget.song.isFavorite
                          ? colors.primary
                          : muted.withValues(alpha: _hovered ? 1 : 0.5),
                    ),
                  ),
                ),
                // As tall as the cover, whatever the buttons: a playlist's
                // rows (with buttons) are then as tall as the Library's.
                if (widget.trailing case final trailing?)
                  SizedBox(
                    width: widget.trailingWidth,
                    height: SongTableColumns.cover,
                    child: OverflowBox(
                      maxHeight: double.infinity,
                      alignment: Alignment.centerRight,
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: widget.trailingOnHover
                            ? IgnorePointer(
                                ignoring: !_hovered,
                                child: AnimatedOpacity(
                                  opacity: _hovered ? 1 : 0,
                                  duration: const Duration(milliseconds: 120),
                                  child: trailing,
                                ),
                              )
                            : trailing,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "26 Nov 2026", for the laptop table's Added column.
String shortDate(DateTime date) {
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  return '${date.day} ${months[date.month - 1]} ${date.year}';
}

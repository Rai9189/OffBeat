import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../core/utils/format_duration.dart';
import '../models/song.dart';
import 'cover_art.dart';
import 'equalizer_indicator.dart';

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
    final subtitle = [
      song.artist,
      if (duration != null) formatDuration(duration),
    ].join(' · ');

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
      subtitle: Text(
        subtitle,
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
        text: song.title,
        children: [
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
  static const plays = 56.0;
  static const time = 56.0;
  static const heart = 24.0;
}

/// A song as a row of the laptop's table: number, cover with title and
/// artist, album, plays and length, the way desktop music apps list songs.
class SongTableRow extends StatelessWidget {
  const SongTableRow({
    super.key,
    required this.song,
    this.index = 0,
    this.isCurrent = false,
    this.isPlaying = false,
    this.onTap,
    this.onLongPress,
    this.trailing,
  });

  final Song song;
  final int index;
  final bool isCurrent;
  final bool isPlaying;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final muted = context.colors.onSurfaceVariant;
    final numbers = TextStyle(
      color: muted,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final duration = song.duration;
    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 4, 6),
        child: Row(
          children: [
            SizedBox(
              width: SongTableColumns.number,
              child: Align(
                alignment: Alignment.centerRight,
                child: isCurrent
                    ? EqualizerIndicator(animating: isPlaying)
                    : Text('${index + 1}', style: numbers),
              ),
            ),
            const SizedBox(width: 16),
            CoverArt(
              coverPath: song.coverPath,
              title: song.title,
              artist: song.artist,
              size: 40,
              borderRadius: Radii.small,
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 5,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  DefaultTextStyle.merge(
                    style: TextStyle(
                      color: isCurrent ? context.colors.primary : null,
                    ),
                    child: SongTitle(song: song),
                  ),
                  Text(
                    song.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: muted),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              flex: 3,
              child: Text(
                song.album ?? '',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: muted),
              ),
            ),
            SizedBox(
              width: SongTableColumns.plays,
              child: Text(
                song.playCount > 0 ? '${song.playCount}' : '',
                textAlign: TextAlign.right,
                style: numbers,
              ),
            ),
            SizedBox(
              width: SongTableColumns.time,
              child: Text(
                duration == null ? '' : formatDuration(duration),
                textAlign: TextAlign.right,
                style: numbers,
              ),
            ),
            SizedBox(
              width: SongTableColumns.heart,
              child: song.isFavorite
                  ? Icon(
                      Icons.favorite_rounded,
                      size: 16,
                      color: context.colors.primary,
                      semanticLabel: 'Favorite',
                    )
                  : null,
            ),
            ?trailing,
          ],
        ),
      ),
    );
  }
}

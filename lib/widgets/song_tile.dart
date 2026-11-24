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
  });

  final Song song;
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

    return ListTile(
      selected: isCurrent,
      selectedColor: context.colors.primary,
      onTap: onTap,
      onLongPress: onLongPress,
      contentPadding: const EdgeInsets.only(left: 16, right: 4),
      leading: CoverArt(
        coverPath: song.coverPath,
        title: song.title,
        artist: song.artist,
        size: 52,
        borderRadius: Radii.small,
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

/// A song's title in bold with its version after it, quieter, so the title
/// still leads. The same in lists, the mini player and the song menu.
class SongTitle extends StatelessWidget {
  const SongTitle({super.key, required this.song});

  final Song song;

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
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
    );
  }
}

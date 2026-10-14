import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../core/utils/format_duration.dart';
import '../models/song.dart';
import 'cover_art.dart';
import 'equalizer_indicator.dart';

/// One row in a song list: cover, title, artist, duration and a heart.
/// The song that is playing is highlighted in the accent color.
class SongTile extends StatelessWidget {
  const SongTile({
    super.key,
    required this.song,
    this.isCurrent = false,
    this.isPlaying = false,
    this.onTap,
    this.onLongPress,
    this.onToggleFavorite,
    this.trailing,
  });

  final Song song;
  final bool isCurrent;

  /// Whether the current song is playing (animates the equalizer).
  final bool isPlaying;

  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// Shows the heart button when set.
  final VoidCallback? onToggleFavorite;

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
      leading: CoverArt(coverPath: song.coverPath, size: 48, borderRadius: 6),
      title: Text(song.title, maxLines: 1, overflow: TextOverflow.ellipsis),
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
          if (onToggleFavorite != null)
            IconButton(
              tooltip: song.isFavorite
                  ? 'Remove from favorites'
                  : 'Add to favorites',
              icon: Icon(
                song.isFavorite ? Icons.favorite : Icons.favorite_border,
                color: song.isFavorite
                    ? context.colors.primary
                    : context.colors.onSurfaceVariant,
              ),
              onPressed: onToggleFavorite,
            ),
          ?trailing,
        ],
      ),
    );
  }
}

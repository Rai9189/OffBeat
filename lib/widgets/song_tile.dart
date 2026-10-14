import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../core/utils/format_duration.dart';
import '../models/song.dart';
import 'cover_art.dart';

/// One row in a song list: cover, title, artist and duration.
/// The song that is playing is highlighted in the accent color.
class SongTile extends StatelessWidget {
  const SongTile({
    super.key,
    required this.song,
    this.isCurrent = false,
    this.onTap,
    this.onLongPress,
    this.trailing,
  });

  final Song song;
  final bool isCurrent;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// Replaces the duration on the right, e.g. a drag handle in playlists.
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final duration = song.duration;

    return ListTile(
      selected: isCurrent,
      selectedColor: OffBeatColors.accent,
      onTap: onTap,
      onLongPress: onLongPress,
      leading: CoverArt(coverPath: song.coverPath, size: 48, borderRadius: 6),
      title: Text(song.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        song.artist,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(color: OffBeatColors.textSecondary),
      ),
      trailing:
          trailing ??
          (isCurrent
              ? const Icon(Icons.equalizer, color: OffBeatColors.accent)
              : duration == null
              ? null
              : Text(
                  formatDuration(duration),
                  style: const TextStyle(color: OffBeatColors.textSecondary),
                )),
    );
  }
}

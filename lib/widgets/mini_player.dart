import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme.dart';
import '../models/song.dart';
import '../providers/player_provider.dart';
import 'cover_art.dart';
import 'player_controls.dart';
import 'song_tile.dart';

/// Small always-visible player at the bottom of the screen.
/// Hidden until a song has been started.
class MiniPlayer extends ConsumerWidget {
  const MiniPlayer({super.key, this.onTap});

  /// Usually opens the Now Playing screen.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final song = ref.watch(currentSongProvider).value;
    // Slides up the first time a song plays, instead of popping in.
    return AnimatedSwitcher(
      duration: context.motion(const Duration(milliseconds: 250)),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, animation) => SizeTransition(
        sizeFactor: animation,
        alignment: Alignment.bottomCenter,
        child: FadeTransition(opacity: animation, child: child),
      ),
      child: song == null
          ? const SizedBox.shrink()
          : _Player(song: song, onTap: onTap),
    );
  }
}

class _Player extends ConsumerWidget {
  const _Player({required this.song, required this.onTap});

  final Song song;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final handler = ref.watch(audioHandlerProvider);
    final isPlaying = ref.watch(playerStateProvider).value?.playing ?? false;
    final position = ref.watch(positionProvider).value ?? Duration.zero;
    final duration = ref.watch(durationProvider).value ?? Duration.zero;
    final progress = duration.inMilliseconds > 0
        ? (position.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0)
        : 0.0;

    // A card floating above the navigation bar, with the progress along
    // its bottom edge.
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
        child: Material(
          color: context.colors.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(Radii.medium),
          clipBehavior: Clip.antiAlias,
          child: GestureDetector(
            onVerticalDragEnd: (details) {
              if ((details.primaryVelocity ?? 0) < -300) onTap?.call();
            },
            onHorizontalDragEnd: (details) {
              final velocity = details.primaryVelocity ?? 0;
              if (velocity < -300) handler.skipToNext();
              if (velocity > 300) handler.skipToPrevious();
            },
            child: InkWell(
              onTap: onTap,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 8, 4, 8),
                    child: Row(
                      children: [
                        Hero(
                          tag: nowPlayingCoverTag,
                          flightShuttleBuilder: coverFlightShuttle,
                          child: CoverArt(
                            coverPath: song.coverPath,
                            size: 48,
                            borderRadius: Radii.small,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SongTitle(song: song),
                              Text(
                                song.artist,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.bodyMedium
                                    ?.copyWith(
                                      color: context.colors.onSurfaceVariant,
                                    ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Previous',
                          icon: const Icon(Icons.skip_previous_rounded),
                          onPressed: handler.skipToPrevious,
                        ),
                        IconButton(
                          tooltip: isPlaying ? 'Pause' : 'Play',
                          iconSize: 32,
                          icon: PlayPauseIcon(isPlaying: isPlaying),
                          onPressed: isPlaying ? handler.pause : handler.play,
                        ),
                        IconButton(
                          tooltip: 'Next',
                          icon: const Icon(Icons.skip_next_rounded),
                          onPressed: handler.skipToNext,
                        ),
                      ],
                    ),
                  ),
                  LinearProgressIndicator(
                    value: progress,
                    minHeight: 2,
                    backgroundColor: context.colors.onSurface.withValues(
                      alpha: 0.08,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

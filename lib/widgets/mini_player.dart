import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/layout.dart';
import '../core/theme.dart';
import '../models/song.dart';
import '../providers/player_provider.dart';
import '../screens/now_playing_screen.dart';
import 'cover_art.dart';
import 'glass.dart';
import 'player_controls.dart';
import 'song_tile.dart';

/// Small always-visible player at the bottom of the screen.
/// Hidden until a song has been started.
class MiniPlayer extends ConsumerWidget {
  const MiniPlayer({super.key, this.onTap, this.compact = false});

  /// Usually opens the Now Playing screen.
  final VoidCallback? onTap;

  /// Slim, with play/pause only: sits inside the folded tab bar.
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The laptop layout has its player bar instead.
    if (context.isWideLayout) return const SizedBox.shrink();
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
          : _Player(song: song, onTap: onTap, compact: compact),
    );
  }
}

class _Player extends ConsumerWidget {
  const _Player({
    required this.song,
    required this.onTap,
    required this.compact,
  });

  final Song song;
  final VoidCallback? onTap;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final handler = ref.watch(audioHandlerProvider);
    final isPlaying = ref.watch(playerStateProvider).value?.playing ?? false;
    final position = ref.watch(positionProvider).value ?? Duration.zero;
    final duration = ref.watch(durationProvider).value ?? Duration.zero;
    final progress = duration.inMilliseconds > 0
        ? (position.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0)
        : 0.0;

    // A glass card floating above the navigation bar, with the progress
    // along its bottom edge.
    return SafeArea(
      top: false,
      child: Padding(
        padding: compact
            ? EdgeInsets.zero
            : const EdgeInsets.fromLTRB(8, 8, 8, 4),
        child: Glass(
          color: context.colors.glassRaised,
          borderRadius: BorderRadius.circular(
            compact ? Radii.pill : Radii.large,
          ),
          outlined: true,
          child: Material(
            type: MaterialType.transparency,
            child: _PullUp(
              child: GestureDetector(
                onHorizontalDragEnd: (details) {
                  final velocity = details.primaryVelocity ?? 0;
                  if (velocity.abs() > 300) HapticFeedback.selectionClick();
                  if (velocity < -300) handler.skipToNext();
                  if (velocity > 300) handler.skipToPrevious();
                },
                child: InkWell(
                  onTap: onTap,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Padding(
                        padding: compact
                            ? const EdgeInsets.fromLTRB(6, 4, 2, 4)
                            : const EdgeInsets.fromLTRB(8, 8, 4, 8),
                        child: Row(
                          children: [
                            Hero(
                              tag: nowPlayingCoverTag,
                              flightShuttleBuilder: coverFlightShuttle,
                              child: CoverArt(
                                coverPath: song.coverPath,
                                title: song.title,
                                artist: song.artist,
                                size: compact ? 36 : 48,
                                borderRadius: compact
                                    ? Radii.pill
                                    : Radii.small,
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
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodyMedium
                                        ?.copyWith(
                                          color:
                                              context.colors.onSurfaceVariant,
                                        ),
                                  ),
                                ],
                              ),
                            ),
                            if (!compact)
                              IconButton(
                                tooltip: 'Previous',
                                icon: const Icon(Icons.skip_previous_rounded),
                                onPressed: () {
                                  HapticFeedback.selectionClick();
                                  handler.skipToPrevious();
                                },
                              ),
                            IconButton(
                              tooltip: isPlaying ? 'Pause' : 'Play',
                              iconSize: 32,
                              icon: PlayPauseIcon(isPlaying: isPlaying),
                              onPressed: () {
                                // A light tap felt in the hand, as in other music apps.
                                HapticFeedback.lightImpact();
                                isPlaying ? handler.pause() : handler.play();
                              },
                            ),
                            if (!compact)
                              IconButton(
                                tooltip: 'Next',
                                icon: const Icon(Icons.skip_next_rounded),
                                onPressed: () {
                                  HapticFeedback.selectionClick();
                                  handler.skipToNext();
                                },
                              ),
                          ],
                        ),
                      ),
                      if (!compact)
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
        ),
      ),
    );
  }
}

/// Pulling the mini player up brings Now Playing up with the finger; let go
/// and it opens, or drops back if it was hardly moved.
class _PullUp extends StatefulWidget {
  const _PullUp({required this.child});

  final Widget child;

  @override
  State<_PullUp> createState() => _PullUpState();
}

class _PullUpState extends State<_PullUp> {
  NowPlayingPull? _pull;

  void _start() {
    final pull = _pull = NowPlayingPull();
    Navigator.of(context).push(NowPlayingScreen.route(pull: pull));
  }

  void _end(double velocity) {
    _pull?.end(velocity);
    _pull = null;
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onVerticalDragStart: (_) => _start(),
      onVerticalDragUpdate: (details) => _pull?.update(details.delta.dy),
      onVerticalDragEnd: (details) => _end(details.velocity.pixelsPerSecond.dy),
      onVerticalDragCancel: () => _end(0),
      child: widget.child,
    );
  }
}

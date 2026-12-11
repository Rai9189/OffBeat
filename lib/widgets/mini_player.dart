import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/layout.dart';
import '../core/theme.dart';
import '../models/song.dart';
import '../providers/player_provider.dart';
import '../providers/theme_provider.dart';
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
    final light = Theme.of(context).brightness == Brightness.light;

    // A glass pill over the tab bar: cover, title, play with the song's
    // progress as a thin ring round it, and next. Swipe for the previous
    // song, pull up for Now Playing.
    return SafeArea(
      top: false,
      child: Padding(
        padding: compact
            ? EdgeInsets.zero
            : const EdgeInsets.fromLTRB(8, 8, 8, 4),
        child: Glass(
          // In light mode a step darker than the page, with a clear edge:
          // the page's own color made it melt into it.
          color: light
              ? Color.alphaBlend(
                  context.colors.onSurface.withValues(alpha: 0.06),
                  context.colors.glassRaised,
                )
              : context.colors.glassRaised,
          borderRadius: BorderRadius.circular(Radii.pill),
          outlined: true,
          outlineAlpha: light ? 0.14 : 0.08,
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
                            : const EdgeInsets.fromLTRB(8, 7, 6, 7),
                        child: Row(
                          children: [
                            _Disc(
                              size: compact ? 36 : 42,
                              child: Hero(
                                tag: nowPlayingCoverTag,
                                flightShuttleBuilder: coverFlightShuttle,
                                child: CoverArt(
                                  coverPath: song.coverPath,
                                  title: song.title,
                                  artist: song.artist,
                                  size: compact ? 36 : 42,
                                  borderRadius: Radii.pill,
                                ),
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
                                    song.artistLine,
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
                            // The song's progress as a ring round play.
                            Stack(
                              alignment: Alignment.center,
                              children: [
                                SizedBox.square(
                                  dimension: 36,
                                  child: CircularProgressIndicator(
                                    value: progress,
                                    strokeWidth: 2,
                                    strokeCap: StrokeCap.round,
                                    backgroundColor: context.colors.onSurface
                                        .withValues(alpha: 0.12),
                                  ),
                                ),
                                IconButton(
                                  tooltip: isPlaying ? 'Pause' : 'Play',
                                  iconSize: 24,
                                  icon: PlayPauseIcon(isPlaying: isPlaying),
                                  onPressed: () {
                                    // A light tap felt in the hand, as in
                                    // other music apps.
                                    HapticFeedback.lightImpact();
                                    isPlaying
                                        ? handler.pause()
                                        : handler.play();
                                  },
                                ),
                              ],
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

/// The cover as a record: round, so it matches the pill around it, and
/// turning slowly while the song plays when Look › Spin the cover is on
/// (still when motion is reduced).
class _Disc extends ConsumerStatefulWidget {
  const _Disc({required this.size, required this.child});

  final double size;
  final Widget child;

  @override
  ConsumerState<_Disc> createState() => _DiscState();
}

class _DiscState extends ConsumerState<_Disc>
    with SingleTickerProviderStateMixin {
  // One turn in 12 s: noticeable, never busy.
  late final _turn = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 12),
  );

  @override
  void dispose() {
    _turn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final playing = ref.watch(
      playerStateProvider.select((state) => state.value?.playing ?? false),
    );
    final spin =
        ref.watch(appearanceProvider.select((look) => look.spinCover)) &&
        !MediaQuery.disableAnimationsOf(context);
    if (playing && spin) {
      if (!_turn.isAnimating) _turn.repeat();
    } else if (_turn.isAnimating) {
      _turn.stop();
    }
    // Switched off: back to upright rather than stopped at an angle.
    if (!spin && _turn.value != 0) _turn.value = 0;
    return SizedBox.square(
      dimension: widget.size,
      child: RotationTransition(turns: _turn, child: widget.child),
    );
  }
}

part of '../lyrics_view.dart';

class _Line extends StatelessWidget {
  const _Line({
    required this.line,
    required this.shown,
    this.translation,
    required this.distance,
    required this.blur,
    required this.style,
    required this.gap,
    required this.onTap,
    this.onLongPress,
  });

  final LyricLine line;

  /// The words to show and, under them, their romanization (or null).
  final (String, String?) shown;

  /// The line in another language, under the rest; null when hidden.
  final String? translation;
  final double distance;
  final bool blur;
  final TextStyle style;

  /// For the break being played: when it starts and ends, to light the
  /// dots as it passes.
  final (Duration, Duration)? gap;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  /// [values] read at a fractional [at], ending on the last entry.
  static double _at(List<double> values, double at) {
    final i = at.floor().clamp(0, values.length - 1);
    final next = math.min(i + 1, values.length - 1);
    final t = (at - i).clamp(0.0, 1.0);
    return values[i] + (values[next] - values[i]) * t;
  }

  /// How long switching あ / A / あA or 文A takes: the words cross-fade
  /// and the line grows or shrinks to its new height.
  static const _switch = Duration(milliseconds: 220);

  /// [child] fading in over what it replaces, from the top left, where
  /// the words start. [child] needs a key that changes with what it shows.
  static Widget _fade(BuildContext context, Widget child) => AnimatedSwitcher(
    duration: context.motion(_switch),
    switchInCurve: Curves.easeOut,
    switchOutCurve: Curves.easeIn,
    layoutBuilder: (current, previous) =>
        Stack(alignment: Alignment.topLeft, children: [...previous, ?current]),
    child: child,
  );

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(Radii.medium),
      onTap: onTap,
      onLongPress: onLongPress,
      onSecondaryTap: onLongPress,
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: distance),
        duration: context.motion(const Duration(milliseconds: 450)),
        curve: Curves.easeOutCubic,
        builder: (context, d, _) {
          final alpha = _at(_falloffAlpha, d);
          final sigma = blur ? _at(_falloffBlur, d) : 0.0;
          final (text, sub) = shown;
          Widget content = line.text.isEmpty
              ? (gap == null
                    ? _GapDots(progress: null, color: style.color!)
                    // Its own layer: the dots follow the position, and
                    // the blurred lines around them needn't be redrawn.
                    : RepaintBoundary(
                        child: _PlayingGap(gap: gap!, color: style.color!),
                      ))
              // Switching what the line shows fades the words and eases
              // the line to its new height, so the eye keeps its place.
              : AnimatedSize(
                  duration: context.motion(_switch),
                  curve: Curves.easeInOutCubic,
                  alignment: Alignment.topLeft,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _fade(
                        context,
                        Text(
                          text,
                          key: ValueKey(text),
                          style: style.copyWith(
                            color: style.color!.withValues(alpha: alpha),
                          ),
                        ),
                      ),
                      // The romanization, smaller, under the original.
                      _fade(
                        context,
                        sub == null
                            ? const SizedBox(key: ValueKey('no-sub'), width: 0)
                            : Padding(
                                key: ValueKey(sub),
                                padding: const EdgeInsets.only(top: 2),
                                child: Text(
                                  sub,
                                  style: style.copyWith(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w600,
                                    height: 1.25,
                                    color: style.color!.withValues(
                                      alpha: alpha * 0.7,
                                    ),
                                  ),
                                ),
                              ),
                      ),
                      // The translation, quieter still, so the sung words
                      // lead.
                      _fade(
                        context,
                        translation == null
                            ? const SizedBox(
                                key: ValueKey('no-translation'),
                                width: 0,
                              )
                            : Padding(
                                key: ValueKey(translation),
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(
                                  translation!,
                                  style: style.copyWith(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w500,
                                    height: 1.3,
                                    color: style.color!.withValues(
                                      alpha: alpha * 0.6,
                                    ),
                                  ),
                                ),
                              ),
                      ),
                    ],
                  ),
                );
          if (line.text.isEmpty) {
            content = Opacity(opacity: alpha, child: content);
          }
          // The sung line a touch larger than the rest.
          content = Transform.scale(
            scale: 1 - math.min(d, 1) * 0.02,
            alignment: Alignment.centerLeft,
            child: content,
          );
          if (sigma > 0.05) {
            content = ImageFiltered(
              imageFilter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
              child: content,
            );
          }
          return RepaintBoundary(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
              child: content,
            ),
          );
        },
      ),
    );
  }
}

/// The dots of the break being played, lit as the position passes.
class _PlayingGap extends ConsumerWidget {
  const _PlayingGap({required this.gap, required this.color});

  final (Duration, Duration) gap;
  final Color color;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (start, end) = gap;
    final length = (end - start).inMilliseconds;
    // Only the third the position is in matters to the dots.
    final progress = ref.watch(
      positionProvider.select((position) {
        if (length <= 0) return 1.0;
        final at = (position.value ?? Duration.zero) - start;
        final done = (at.inMilliseconds / length).clamp(0.0, 1.0);
        return (done * 3).floor() / 3 + 0.001;
      }),
    );
    return _GapDots(progress: progress, color: color);
  }
}

/// An instrumental break, counted out with three dots that light up as it
/// passes; unlit while it isn't the part playing.
class _GapDots extends StatelessWidget {
  const _GapDots({required this.progress, required this.color});

  final double? progress;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final progress = this.progress;
    return Row(
      children: [
        for (var i = 0; i < 3; i++)
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: AnimatedContainer(
              duration: context.motion(const Duration(milliseconds: 300)),
              width: 12,
              height: 12,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: color.withValues(
                  alpha: progress != null && progress > i / 3 ? 1 : 0.3,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// One choice in a [_Pill].
typedef _Segment = ({String label, String tooltip, VoidCallback onTap});

/// A pill of frosted glass, the song's colors showing through, with
/// [segments] side by side. A solid highlight, which reads on any cover,
/// slides to the [selected] one; with none selected it fades away.
class _Pill extends StatelessWidget {
  const _Pill({required this.segments, required this.selected});

  final List<_Segment> segments;
  final int? selected;

  static const _width = 52.0;
  static const _height = 36.0;

  /// Room above and below that takes taps too: 48 high in all, as a
  /// finger needs.
  static const _around = 6.0;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final motion = context.motion(const Duration(milliseconds: 250));
    final n = segments.length;
    final at = selected ?? 0;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      // The segments themselves are the buttons for a screen reader.
      excludeFromSemantics: true,
      onTapUp: (tap) {
        HapticFeedback.selectionClick();
        segments[(tap.localPosition.dx ~/ _width).clamp(0, n - 1)].onTap();
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: _around),
        child: Glass(
          color: colors.onSurface.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(Radii.pill),
          child: SizedBox(
            width: _width * n,
            height: _height,
            child: Stack(
              children: [
                AnimatedAlign(
                  alignment: Alignment(n == 1 ? 0 : -1 + 2 * at / (n - 1), 0),
                  duration: motion,
                  curve: Curves.easeOutCubic,
                  child: AnimatedOpacity(
                    opacity: selected == null ? 0 : 1,
                    duration: motion,
                    child: Container(
                      width: _width,
                      height: _height,
                      decoration: ShapeDecoration(
                        shape: const StadiumBorder(),
                        color: colors.primary,
                      ),
                    ),
                  ),
                ),
                Material(
                  type: MaterialType.transparency,
                  child: Row(
                    children: [
                      for (final (i, segment) in segments.indexed)
                        Tooltip(
                          message: segment.tooltip,
                          child: InkWell(
                            // The touch ripple keeps to the pill's shape.
                            customBorder: const StadiumBorder(),
                            onTap: () {
                              HapticFeedback.selectionClick();
                              segment.onTap();
                            },
                            child: SizedBox(
                              width: _width,
                              height: _height,
                              child: Center(
                                child: AnimatedDefaultTextStyle(
                                  duration: motion,
                                  style: DefaultTextStyle.of(context).style
                                      .copyWith(
                                        fontWeight: FontWeight.w800,
                                        // The one in use in the accent; the
                                        // others quiet.
                                        color: i == selected
                                            ? colors.onPrimary
                                            : colors.onSurfaceVariant,
                                      ),
                                  child: Text(segment.label),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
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

/// The song that plays next, under the lyrics' last line; a tap skips to
/// it. Nothing when the queue ends here.
class _UpNext extends ConsumerWidget {
  const _UpNext();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final queue = ref.watch(queueProvider).value;
    final index = queue?.index;
    if (queue == null || index == null || index + 1 >= queue.entries.length) {
      return const SizedBox.shrink();
    }
    final song = queue.entries[index + 1].song;
    final colors = context.colors;
    final text = Theme.of(context).textTheme;
    return Align(
      alignment: Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Material(
          color: colors.onSurface.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(Radii.medium),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: ref.read(audioHandlerProvider).skipToNext,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  CoverArt(
                    coverPath: song.coverPath,
                    title: song.title,
                    artist: song.artist,
                    size: 48,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'UP NEXT',
                          style: text.labelSmall?.copyWith(
                            color: colors.onSurface.withValues(alpha: 0.6),
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.2,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          song.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: text.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          song.artistLine,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: text.bodySmall?.copyWith(
                            color: colors.onSurface.withValues(alpha: 0.7),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    Icons.skip_next_rounded,
                    color: colors.onSurface.withValues(alpha: 0.7),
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

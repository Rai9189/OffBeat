import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme.dart';
import 'cover_art.dart';
import 'mesh_backdrop.dart';

/// How much of the page color (0 to 1) to lay over a cover so text in
/// [text] reads on it (contrast 4.5:1), and never less than [atLeast].
/// Checked on each of the cover's [corners], as the text sits all over the
/// screen: a white cover needs much more than a dark one.
double backdropShade({
  required List<Color>? corners,
  required Color surface,
  required Color text,
  required double atLeast,
}) {
  var shade = atLeast;
  for (final corner in corners ?? const <Color>[]) {
    while (shade < 0.95 &&
        AppTheme.contrast(text, Color.lerp(corner, surface, shade)!) < 4.5) {
      shade += 0.05;
    }
  }
  return shade.clamp(0, 0.95);
}

/// A cover blown up and blurred to fill its space, so a page takes on the
/// album's colors. Fades over when the cover changes. Used behind Now
/// Playing and the album and artist headers.
class CoverBackdrop extends ConsumerWidget {
  const CoverBackdrop({
    super.key,
    required this.coverPath,
    this.fullScreen = false,
  });

  final String? coverPath;

  /// Behind a whole screen (Now Playing): blurred further, and darker
  /// towards the bottom, where the controls sit.
  final bool fullScreen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final coverPath = this.coverPath;
    // Clipped: a blur spreads past its box, and below the header that
    // showed as a band of raw cover colors.
    return RepaintBoundary(
      child: ClipRect(
        child: AnimatedSwitcher(
          duration: context.motion(const Duration(milliseconds: 600)),
          child: coverPath == null
              ? const SizedBox.expand()
              : Stack(
                  key: ValueKey(coverPath),
                  fit: StackFit.expand,
                  children: [
                    // No live blur: a cover decoded tiny and stretched
                    // with smooth (cubic) scaling looks just as soft, and
                    // costs nothing per frame, where a blur filter is
                    // redrawn every frame on the phone.
                    Image(
                      image: coverImage(coverPath, width: fullScreen ? 10 : 14),
                      fit: BoxFit.cover,
                      filterQuality: FilterQuality.high,
                      gaplessPlayback: true,
                      errorBuilder: (_, _, _) => const SizedBox.shrink(),
                    ),
                    // Keeps the text readable over bright or busy covers.
                    if (fullScreen)
                      _Shade(coverPath: coverPath)
                    else
                      ColoredBox(
                        color: context.colors.surface.withValues(alpha: 0.6),
                      ),
                  ],
                ),
        ),
      ),
    );
  }
}

/// The page color over a full-screen cover: lighter at the top, darker
/// towards the controls, and darker all over when the cover is bright, so
/// the title and times stay readable on a white cover too.
class _Shade extends ConsumerWidget {
  const _Shade({required this.coverPath});

  final String coverPath;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final shade = backdropShade(
      corners: ref.watch(coverCornersProvider(coverPath)).value,
      surface: colors.surface,
      text: colors.onSurface,
      atLeast: 0.35,
    );
    return AnimatedContainer(
      duration: context.motion(const Duration(milliseconds: 300)),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            for (final base in const [0.35, 0.55, 0.8])
              colors.surface.withValues(alpha: base > shade ? base : shade),
          ],
        ),
      ),
    );
  }
}

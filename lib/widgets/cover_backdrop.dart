import 'package:flutter/material.dart';

import '../core/theme.dart';
import 'cover_art.dart';

/// A cover blown up and blurred to fill its space, so a page takes on the
/// album's colors. Fades over when the cover changes. Used behind Now
/// Playing and the album and artist headers.
class CoverBackdrop extends StatelessWidget {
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
  Widget build(BuildContext context) {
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
                      DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              context.colors.surface.withValues(alpha: 0.35),
                              context.colors.surface.withValues(alpha: 0.55),
                              context.colors.surface.withValues(alpha: 0.8),
                            ],
                          ),
                        ),
                      )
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

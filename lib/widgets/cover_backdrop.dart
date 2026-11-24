import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../core/theme.dart';
import 'cover_art.dart';

/// A cover blown up and blurred to fill its space, so a page takes on the
/// album's colors. Fades over when the cover changes. Used behind Now
/// Playing and the album and artist headers.
class CoverBackdrop extends StatelessWidget {
  const CoverBackdrop({super.key, required this.coverPath});

  final String? coverPath;

  @override
  Widget build(BuildContext context) {
    final coverPath = this.coverPath;
    return RepaintBoundary(
      child: AnimatedSwitcher(
        duration: context.motion(const Duration(milliseconds: 600)),
        child: coverPath == null
            ? const SizedBox.expand()
            : Stack(
                key: ValueKey(coverPath),
                fit: StackFit.expand,
                children: [
                  ImageFiltered(
                    imageFilter: ImageFilter.blur(
                      sigmaX: 40,
                      sigmaY: 40,
                      tileMode: TileMode.clamp,
                    ),
                    // A tiny decode is enough under this much blur, and
                    // keeps it cheap.
                    child: Image(
                      image: coverImage(coverPath, width: 64),
                      fit: BoxFit.cover,
                      gaplessPlayback: true,
                      errorBuilder: (_, _, _) => const SizedBox.shrink(),
                    ),
                  ),
                  // Keeps the text readable over bright or busy covers.
                  ColoredBox(
                    color: context.colors.surface.withValues(alpha: 0.6),
                  ),
                ],
              ),
      ),
    );
  }
}

import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme.dart';
import '../providers/player_provider.dart';
import '../providers/theme_provider.dart';
import 'cover_backdrop.dart';

/// The chosen background (Look › Background) behind every page.
class AppBackdrop extends ConsumerWidget {
  const AppBackdrop({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = ref.watch(appearanceProvider);
    final cover = look.backdrop == Backdrop.cover
        ? ref.watch(currentSongProvider.select((s) => s.value?.coverPath))
        : null;
    return BackdropView(
      kind: look.backdrop,
      dim: look.dim,
      photoPath: look.photoPath,
      coverPath: cover,
    );
  }
}

/// One background, at any size: the whole screen, or a tile in Look.
class BackdropView extends StatelessWidget {
  const BackdropView({
    super.key,
    required this.kind,
    this.dim = 0.6,
    this.photoPath,
    this.coverPath,
  });

  final Backdrop kind;
  final double dim;
  final String? photoPath;
  final String? coverPath;

  @override
  Widget build(BuildContext context) {
    final ink = OffBeatColors.ink;
    final Widget picture = switch (kind) {
      Backdrop.plain => ColoredBox(color: context.colors.surface),
      Backdrop.black => const ColoredBox(color: Colors.black),
      Backdrop.cover => CoverBackdrop(coverPath: coverPath, fullScreen: true),
      Backdrop.photo =>
        photoPath == null
            ? ColoredBox(color: ink)
            : Image.file(
                File(photoPath!),
                fit: BoxFit.cover,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) => ColoredBox(color: ink),
              ),
      Backdrop.vinyl || Backdrop.grille || Backdrop.tape => CustomPaint(
        painter: _PatternPainter(
          kind,
          line: OffBeatColors.textPrimary,
          accent: context.colors.primary,
        ),
        child: const SizedBox.expand(),
      ),
    };
    return RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(color: ink),
          picture,
          // Darkened so text and covers read well on any picture.
          if (kind.dims) ColoredBox(color: Colors.black.withValues(alpha: dim)),
        ],
      ),
    );
  }
}

/// Faint line drawings from music gear, in [line] with a touch of [accent].
/// Sized from the box, so a small tile looks like the full screen.
class _PatternPainter extends CustomPainter {
  _PatternPainter(this.kind, {required this.line, required this.accent});

  final Backdrop kind;
  final Color line;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final unit = math.min(w, h);
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(0.6, unit * 0.0025)
      ..color = line.withValues(alpha: 0.07);
    final fill = Paint()..color = line.withValues(alpha: 0.08);
    final lit = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1, unit * 0.006)
      ..color = accent.withValues(alpha: 0.35);

    switch (kind) {
      case Backdrop.vinyl:
        // A record peeking in from the lower right: grooves, label, hole.
        final center = Offset(w * 0.95, h * 0.82);
        final outer = unit * 1.05;
        for (var r = outer * 0.3; r < outer; r += unit * 0.018) {
          canvas.drawCircle(center, r, stroke);
        }
        canvas.drawCircle(center, outer * 0.26, lit);
        canvas.drawCircle(center, outer * 0.03, fill);
      case Backdrop.grille:
        // A speaker grille: a grid of holes, a few lit like a level.
        final gap = math.max(6.0, unit * 0.04);
        final radius = gap * 0.16;
        for (var y = gap / 2; y < h; y += gap) {
          for (var x = gap / 2; x < w; x += gap) {
            canvas.drawCircle(Offset(x, y), radius, fill);
          }
        }
      case Backdrop.tape:
        // A cassette window: two reels and the tape running between them.
        final top = h * 0.2;
        final reel = unit * 0.17;
        final left = Offset(w * 0.3, top);
        final right = Offset(w * 0.7, top);
        for (final c in [left, right]) {
          canvas.drawCircle(c, reel, stroke);
          canvas.drawCircle(c, reel * 0.35, stroke);
          for (var i = 0; i < 6; i++) {
            final a = i * math.pi / 3;
            canvas.drawLine(
              c + Offset(math.cos(a), math.sin(a)) * reel * 0.35,
              c + Offset(math.cos(a), math.sin(a)) * reel * 0.7,
              stroke,
            );
          }
        }
        canvas.drawLine(
          left + Offset(-reel, reel * 1.6),
          right + Offset(reel, reel * 1.6),
          lit,
        );
        final window = Rect.fromCenter(
          center: Offset(w / 2, top),
          width: w * 0.8,
          height: reel * 2.8,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(window, Radius.circular(reel * 0.3)),
          stroke,
        );
        // Label lines under the window.
        for (var i = 1; i <= 3; i++) {
          final y = window.bottom + reel * 0.6 * i;
          canvas.drawLine(Offset(w * 0.1, y), Offset(w * 0.9, y), stroke);
        }
      case Backdrop.plain || Backdrop.black || Backdrop.cover || Backdrop.photo:
        break;
    }
  }

  @override
  bool shouldRepaint(_PatternPainter old) =>
      old.kind != kind || old.line != line || old.accent != accent;
}

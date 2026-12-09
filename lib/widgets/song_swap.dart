import 'package:flutter/material.dart';

import '../core/theme.dart';

/// Swaps [child] for the next song's softly: the old one fades out while
/// the new one fades in, rising a little into place. Give [child] a key
/// that changes with the song.
class SongSwap extends StatelessWidget {
  const SongSwap({
    super.key,
    required this.child,
    this.alignment = Alignment.centerLeft,
    this.rise = 0.15,
    this.duration = const Duration(milliseconds: 350),
  });

  final Widget child;

  /// Where both sit while they overlap.
  final Alignment alignment;

  /// How far the new one rises, as a share of its own height.
  final double rise;

  final Duration duration;

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: context.motion(duration),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      layoutBuilder: (current, previous) =>
          Stack(alignment: alignment, children: [...previous, ?current]),
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: SlideTransition(
          position: Tween(
            begin: Offset(0, rise),
            end: Offset.zero,
          ).animate(animation),
          child: child,
        ),
      ),
      child: child,
    );
  }
}

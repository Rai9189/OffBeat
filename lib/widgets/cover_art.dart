import 'dart:io';
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../core/theme.dart';

/// Hero tag shared by the mini player and Now Playing covers, so the cover
/// grows into place when Now Playing opens.
const nowPlayingCoverTag = 'now-playing-cover';

/// Hero flight between the mini player and Now Playing covers: the corners
/// round off gradually instead of jumping at the end.
Widget coverFlightShuttle(
  BuildContext flightContext,
  Animation<double> animation,
  HeroFlightDirection direction,
  BuildContext fromHeroContext,
  BuildContext toHeroContext,
) {
  // Now Playing's cover sits in an AnimatedSwitcher, for song changes.
  CoverArt cover(BuildContext context) =>
      switch ((context.widget as Hero).child) {
        AnimatedSwitcher(:final CoverArt child) => child,
        final child => child as CoverArt,
      };
  final from = cover(fromHeroContext);
  final to = cover(toHeroContext);
  // On a pop the animation runs backwards, from 1 to 0.
  final (start, end) = direction == HeroFlightDirection.push
      ? (from, to)
      : (to, from);
  return AnimatedBuilder(
    animation: animation,
    builder: (context, _) => CoverArt(
      coverPath: to.coverPath,
      borderRadius: lerpDouble(
        start.borderRadius,
        end.borderRadius,
        animation.value,
      )!,
    ),
  );
}

/// Square cover image. Shows the OffBeat logo when the song has no cover.
class CoverArt extends StatelessWidget {
  const CoverArt({
    super.key,
    required this.coverPath,
    this.size,
    this.borderRadius = Radii.small,
  });

  final String? coverPath;

  /// Width and height. When null, fills the available space as a square.
  final double? size;

  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    final fixedSize = size;
    if (fixedSize != null) return _build(context, fixedSize);
    return LayoutBuilder(
      builder: (context, constraints) =>
          _build(context, constraints.biggest.shortestSide),
    );
  }

  Widget _build(BuildContext context, double side) {
    final pixelRatio = MediaQuery.devicePixelRatioOf(context);

    final Widget image = coverPath == null
        ? _placeholder(context, side)
        : Image.file(
            File(coverPath!),
            width: side,
            height: side,
            fit: BoxFit.cover,
            // Decode at display size so long lists stay light on memory.
            cacheWidth: (side * pixelRatio).round(),
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => _placeholder(context, side),
          );

    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: SizedBox.square(dimension: side, child: image),
    );
  }

  Widget _placeholder(BuildContext context, double side) {
    return ColoredBox(
      color: context.colors.surfaceContainer,
      child: Padding(
        padding: EdgeInsets.all(side * 0.12),
        child: SvgPicture.asset(
          'assets/logo/offbeat.svg',
          width: side,
          height: side,
        ),
      ),
    );
  }
}

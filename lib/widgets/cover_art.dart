import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../core/theme.dart';

/// Hero tag shared by the mini player and Now Playing covers, so the cover
/// grows into place when Now Playing opens.
const nowPlayingCoverTag = 'now-playing-cover';

/// Square cover image. Shows the OffBeat logo when the song has no cover.
class CoverArt extends StatelessWidget {
  const CoverArt({
    super.key,
    required this.coverPath,
    this.size,
    this.borderRadius = 8,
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

import 'dart:io';
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../core/theme.dart';
import '../models/song.dart';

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
      title: to.title,
      artist: to.artist,
      borderRadius: lerpDouble(
        start.borderRadius,
        end.borderRadius,
        animation.value,
      )!,
    ),
  );
}

/// A cover from the app's cache, decoded [width] pixels wide when given.
ImageProvider coverImage(String path, {int? width}) {
  final ImageProvider image = FileImage(File(path));
  return width == null
      ? image
      : ResizeImage(image, width: width, policy: ResizeImagePolicy.fit);
}

/// Square cover image. Shows the OffBeat logo when the song has no cover.
class CoverArt extends StatelessWidget {
  const CoverArt({
    super.key,
    required this.coverPath,
    this.title,
    this.artist,
    this.size,
    this.borderRadius = Radii.small,
  });

  final String? coverPath;

  /// Printed on the plain sleeve shown when there is no cover. Without a
  /// title, the OffBeat logo stands in instead.
  final String? title;
  final String? artist;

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
        : Image(
            // Decoded at twice the display size, then scaled down smoothly:
            // decoded at exactly the display size, the picture was resampled
            // again on screen (cards are rarely a whole number of pixels
            // wide, and lift under the mouse) and looked soft. Capped, so a
            // full-screen cover doesn't decode huge.
            image: coverImage(
              coverPath!,
              width: (side * pixelRatio * 2).clamp(1, 1600).round(),
            ),
            width: side,
            height: side,
            fit: BoxFit.cover,
            filterQuality: FilterQuality.medium,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => _placeholder(context, side),
          );

    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: SizedBox.square(dimension: side, child: image),
    );
  }

  Widget _placeholder(BuildContext context, double side) {
    final title = this.title;
    if (title != null && title.trim().isNotEmpty) {
      // Printed artwork: sized to the sleeve, so the phone's text size
      // setting must not make it spill out.
      return MediaQuery.withNoTextScaling(
        child: _Sleeve(
          title: title.trim(),
          artist: artist,
          side: side,
          // A round picture (artists) keeps its text inside the circle.
          round: borderRadius >= side / 2,
        ),
      );
    }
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

/// The printed-ink color of the plain sleeve for [title] by [artist]: the
/// same song always gets the same one.
Color sleeveColor(String title, String? artist) {
  var hash = 0;
  for (final unit in '$title|${artist ?? ''}'.codeUnits) {
    hash = (hash * 31 + unit) & 0x7fffffff;
  }
  return OffBeatColors.sleeves[hash % OffBeatColors.sleeves.length];
}

/// A plain sleeve, like a cassette label: one printed-ink color picked from
/// the song, its title set bold at the bottom and the artist small on top.
/// Small sleeves (list rows) keep only the color and the title's first word.
class _Sleeve extends StatelessWidget {
  const _Sleeve({
    required this.title,
    required this.artist,
    required this.side,
    required this.round,
  });

  final String title;
  final String? artist;
  final double side;
  final bool round;

  @override
  Widget build(BuildContext context) {
    final artist = this.artist;
    final color = sleeveColor(title, artist);
    final small = side < 80;
    return ColoredBox(
      color: color,
      child: Padding(
        padding: EdgeInsets.all(
          side *
              (round
                  ? 0.2
                  : small
                  ? 0.12
                  : 0.09),
        ),
        child: Column(
          crossAxisAlignment: round || small
              ? CrossAxisAlignment.center
              : CrossAxisAlignment.start,
          mainAxisAlignment: round || small
              ? MainAxisAlignment.center
              : MainAxisAlignment.spaceBetween,
          children: [
            if (!small &&
                !round &&
                artist != null &&
                artist != Song.unknownArtist)
              Text(
                artist.toUpperCase(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: OffBeatColors.sleeveText.withValues(alpha: 0.8),
                  fontSize: side * 0.075,
                  fontWeight: FontWeight.w600,
                  letterSpacing: side * 0.006,
                ),
              )
            else
              const SizedBox.shrink(),
            if (round || small)
              // Initials, like a contact picture: the full title is right
              // beside or under it, and a cut-off word reads as a mistake.
              Text(
                _initials(title),
                maxLines: 1,
                style: TextStyle(
                  color: OffBeatColors.sleeveText,
                  fontSize: side * (round ? 0.3 : 0.32),
                  fontWeight: FontWeight.w800,
                  letterSpacing: -side * 0.005,
                ),
              )
            else
              Text(
                title,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: OffBeatColors.sleeveText,
                  fontSize: side * 0.13,
                  fontWeight: FontWeight.w800,
                  height: 1.08,
                  letterSpacing: -side * 0.001,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// "ONE OK ROCK" → "OO", "Olly Murs" → "OM", '"did i tell u"' → "DI".
/// The first letter or digit of each word, so quotes and brackets in titles
/// are skipped.
String initialsOf(String name) {
  final first = RegExp(r'[\p{L}\p{N}]', unicode: true);
  final letters = name
      .split(RegExp(r'[\s_\-]+'))
      .map((word) => first.firstMatch(word)?[0])
      .whereType<String>()
      .take(2)
      .join()
      .toUpperCase();
  return letters.isEmpty ? '♪' : letters;
}

String _initials(String name) => initialsOf(name);

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/core/theme.dart';

void main() {
  test('every skin and accent keeps text readable', () {
    final accents = [
      ...OffBeatColors.accents,
      // Cover colors can be anything, including near black or white.
      const Color(0xFF050505),
      const Color(0xFFFAFAFA),
    ];
    for (final skin in Skin.values) {
      for (final brightness in Brightness.values) {
        for (final accent in accents) {
          final colors = AppTheme.build(
            skin: skin,
            brightness: brightness,
            accent: accent,
          ).colorScheme;
          final name = '${skin.name} $brightness $accent';
          expect(
            AppTheme.contrast(colors.primary, colors.surface),
            greaterThanOrEqualTo(4.5),
            reason: name,
          );
          expect(
            AppTheme.contrast(colors.onSurface, colors.surface),
            greaterThanOrEqualTo(4.5),
            reason: name,
          );
          expect(
            AppTheme.contrast(colors.onPrimary, colors.primary),
            greaterThanOrEqualTo(3),
            reason: name,
          );
        }
      }
    }
  });

  test('a readable accent is left as it is', () {
    expect(
      AppTheme.readableOn(OffBeatColors.accent, OffBeatColors.ink),
      OffBeatColors.accent,
    );
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/core/theme.dart';
import 'package:offbeat/widgets/glass.dart';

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

  test('the default accent is ink in light mode, others stay', () {
    const brick = Color(0xFFD9583B);
    expect(
      AppTheme.accentFor(OffBeatColors.accent, Brightness.light),
      OffBeatColors.ink,
    );
    expect(
      AppTheme.accentFor(OffBeatColors.accent, Brightness.dark),
      OffBeatColors.accent,
    );
    expect(AppTheme.accentFor(brick, Brightness.light), brick);
    final light = AppTheme.build(
      skin: Skin.standard,
      brightness: Brightness.light,
      accent: OffBeatColors.accent,
    ).colorScheme;
    expect(light.primary, OffBeatColors.ink);
  });

  test('a readable accent is left as it is', () {
    expect(
      AppTheme.readableOn(OffBeatColors.accent, OffBeatColors.ink),
      OffBeatColors.accent,
    );
  });

  test('error text reads on pages, cards and pop-ups', () {
    for (final skin in Skin.values) {
      for (final brightness in Brightness.values) {
        // Black is always dark.
        if (brightness != (skin.brightness ?? brightness)) continue;
        final colors = AppTheme.build(
          skin: skin,
          brightness: brightness,
          accent: OffBeatColors.accent,
        ).colorScheme;
        for (final behind in [
          colors.surface,
          colors.surfaceContainer,
          colors.surfaceContainerHigh,
        ]) {
          expect(
            AppTheme.contrast(colors.error, behind),
            greaterThanOrEqualTo(4.5),
            reason: '$skin $brightness on $behind',
          );
        }
      }
    }
  });

  test('names on the tab bar read over a white or black cover', () {
    for (final (brightness, cover) in [
      (Brightness.dark, const Color(0xFFFFFFFF)),
      (Brightness.dark, const Color(0xFF000000)),
      (Brightness.light, const Color(0xFFFFFFFF)),
    ]) {
      final colors = AppTheme.build(
        skin: Skin.standard,
        brightness: brightness,
        accent: OffBeatColors.accent,
      ).colorScheme;
      expect(
        AppTheme.contrast(
          colors.onSurfaceVariant,
          Color.alphaBlend(colors.glassRaised, cover),
        ),
        greaterThanOrEqualTo(4.5),
        reason: '$brightness over $cover',
      );
    }
  });
}

import 'dart:math' as math;

import 'package:flutter/material.dart';

/// All OffBeat brand colors live here.
///
/// To change the color theme later, edit only this file.
abstract final class OffBeatColors {
  /// Main background ("Ink").
  static const ink = Color(0xFF1E1D23);

  /// Cards, mini player and other surfaces.
  static const surface = Color(0xFF2A2930);

  /// Sheets and dialogs, one step above [surface].
  static const raised = Color(0xFF36353D);

  /// Accent color, taken from the "Off Bar" in the logo.
  static const accent = Color(0xFFFFB238);

  /// Primary text.
  static const textPrimary = Color(0xFFFFFFFF);

  /// Secondary text (artist name, durations, hints).
  static const textSecondary = Color(0xFFB4B3BE);

  // Light theme.
  static const paper = Color(0xFFF7F6F3);
  static const paperSurface = Color(0xFFEAE8E3);
  static const textSecondaryOnLight = Color(0xFF5E5E6A);

  /// Accent choices in Settings. The first one is the OffBeat orange.
  static const accents = [
    accent,
    Color(0xFFFF6B6B),
    Color(0xFFFF4FD8),
    Color(0xFFB388FF),
    Color(0xFF5C9DFF),
    Color(0xFF00E5FF),
    Color(0xFF4ADE80),
    Color(0xFFD9A066),
  ];
}

/// A full color set. Default follows Dark/Light/System; the others always
/// use their own brightness.
enum Skin {
  standard('Default', null, OffBeatColors.accent),
  amoled('AMOLED', Brightness.dark, OffBeatColors.accent),
  retro('Retro', Brightness.light, Color(0xFFD9A066)),
  neon('Neon', Brightness.dark, Color(0xFFFF4FD8));

  const Skin(this.label, this.brightness, this.accent);

  final String label;

  /// Null when the skin follows the Dark/Light/System setting.
  final Brightness? brightness;

  /// Accent picked when the user switches to this skin.
  final Color accent;
}

typedef _Palette = ({
  Color background,
  Color surface,
  Color text,
  Color textSecondary,
});

abstract final class AppTheme {
  static ThemeData build({
    required Skin skin,
    required Brightness brightness,
    required Color accent,
  }) {
    final palette = _palette(skin, brightness);
    final dark = brightness == Brightness.dark;
    final primary = readableOn(accent, palette.background);
    return _build(
      ColorScheme(
        brightness: brightness,
        primary: primary,
        onPrimary: _onColor(primary),
        secondary: accent,
        onSecondary: _onColor(accent),
        error: dark ? const Color(0xFFFF6B6B) : const Color(0xFFC62828),
        onError: dark ? OffBeatColors.ink : Colors.white,
        surface: palette.background,
        onSurface: palette.text,
        onSurfaceVariant: palette.textSecondary,
        surfaceContainer: palette.surface,
        surfaceContainerHigh: skin == Skin.standard && dark
            ? OffBeatColors.raised
            : palette.surface,
      ),
    );
  }

  static _Palette _palette(Skin skin, Brightness brightness) {
    switch (skin) {
      case Skin.amoled:
        return (
          background: Colors.black,
          surface: const Color(0xFF141416),
          text: OffBeatColors.textPrimary,
          textSecondary: OffBeatColors.textSecondary,
        );
      case Skin.retro:
        return (
          background: const Color(0xFFF3E9D2),
          surface: const Color(0xFFE6D5B0),
          text: const Color(0xFF3B2A1A),
          textSecondary: const Color(0xFF6E573F),
        );
      case Skin.neon:
        return (
          background: const Color(0xFF0B0A1A),
          surface: const Color(0xFF1A1733),
          text: OffBeatColors.textPrimary,
          textSecondary: const Color(0xFF9C98C7),
        );
      case Skin.standard:
        return brightness == Brightness.dark
            ? (
                background: OffBeatColors.ink,
                surface: OffBeatColors.surface,
                text: OffBeatColors.textPrimary,
                textSecondary: OffBeatColors.textSecondary,
              )
            : (
                background: OffBeatColors.paper,
                surface: OffBeatColors.paperSurface,
                text: OffBeatColors.ink,
                textSecondary: OffBeatColors.textSecondaryOnLight,
              );
    }
  }

  /// [accent], made lighter or darker until it reads well on [background]
  /// (contrast 4.5:1, the WCAG level for normal text).
  static Color readableOn(Color accent, Color background) {
    final darken = background.computeLuminance() > 0.5;
    var hsl = HSLColor.fromColor(accent);
    while (contrast(hsl.toColor(), background) < 4.5) {
      final lightness = hsl.lightness + (darken ? -0.02 : 0.02);
      if (lightness < 0 || lightness > 1) break;
      hsl = hsl.withLightness(lightness);
    }
    return hsl.toColor();
  }

  static double contrast(Color a, Color b) {
    final la = a.computeLuminance();
    final lb = b.computeLuminance();
    return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
  }

  /// Black or white, whichever reads better on [color].
  static Color _onColor(Color color) =>
      contrast(Colors.black, color) >= contrast(Colors.white, color)
      ? OffBeatColors.ink
      : Colors.white;

  static ThemeData _build(ColorScheme colors) {
    return ThemeData(
      useMaterial3: true,
      colorScheme: colors,
      scaffoldBackgroundColor: colors.surface,
      appBarTheme: AppBarTheme(
        backgroundColor: colors.surface,
        foregroundColor: colors.onSurface,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: colors.surfaceContainerHigh,
      ),
      cardTheme: CardThemeData(color: colors.surfaceContainer, elevation: 0),
      listTileTheme: ListTileThemeData(
        iconColor: colors.onSurfaceVariant,
        textColor: colors.onSurface,
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: colors.primary,
        thumbColor: colors.primary,
        inactiveTrackColor: colors.surfaceContainer,
      ),
      dividerColor: colors.surfaceContainer,
    );
  }
}

/// Short access to the current theme's colors: `context.colors.primary`.
///
/// Widgets use these instead of [OffBeatColors] so they also look right in
/// the light theme.
extension ThemeColors on BuildContext {
  ColorScheme get colors => Theme.of(this).colorScheme;
}

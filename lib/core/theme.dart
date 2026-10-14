import 'package:flutter/material.dart';

/// All OffBeat brand colors live here.
///
/// To change the color theme later, edit only this file.
abstract final class OffBeatColors {
  /// Main background ("Ink").
  static const ink = Color(0xFF111114);

  /// Cards, sheets, mini player and other surfaces.
  static const surface = Color(0xFF1D1D22);

  /// Accent color, taken from the "Off Bar" in the logo.
  static const accent = Color(0xFFFFB238);

  /// Primary text.
  static const textPrimary = Color(0xFFFFFFFF);

  /// Secondary text (artist name, durations, hints).
  static const textSecondary = Color(0xFF9A9AA6);

  // Light theme. The accent is darker so it stays readable on white.
  static const paper = Color(0xFFF7F6F3);
  static const paperSurface = Color(0xFFEAE8E3);
  static const accentOnLight = Color(0xFFA35F00);
  static const textSecondaryOnLight = Color(0xFF5E5E6A);
}

abstract final class AppTheme {
  static ThemeData dark() => _build(
    const ColorScheme(
      brightness: Brightness.dark,
      primary: OffBeatColors.accent,
      onPrimary: OffBeatColors.ink,
      secondary: OffBeatColors.accent,
      onSecondary: OffBeatColors.ink,
      error: Color(0xFFFF6B6B),
      onError: OffBeatColors.ink,
      surface: OffBeatColors.ink,
      onSurface: OffBeatColors.textPrimary,
      onSurfaceVariant: OffBeatColors.textSecondary,
      surfaceContainer: OffBeatColors.surface,
      surfaceContainerHigh: OffBeatColors.surface,
    ),
  );

  static ThemeData light() => _build(
    const ColorScheme(
      brightness: Brightness.light,
      primary: OffBeatColors.accentOnLight,
      onPrimary: Colors.white,
      secondary: OffBeatColors.accent,
      onSecondary: OffBeatColors.ink,
      error: Color(0xFFC62828),
      onError: Colors.white,
      surface: OffBeatColors.paper,
      onSurface: OffBeatColors.ink,
      onSurfaceVariant: OffBeatColors.textSecondaryOnLight,
      surfaceContainer: OffBeatColors.paperSurface,
      surfaceContainerHigh: OffBeatColors.paperSurface,
    ),
  );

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

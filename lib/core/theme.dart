import 'package:flutter/material.dart';

/// All OffBeat brand colors live here.
///
/// To change the color theme later, edit only this class.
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
}

abstract final class AppTheme {
  static ThemeData dark() {
    const colorScheme = ColorScheme(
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
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: OffBeatColors.ink,
      appBarTheme: const AppBarTheme(
        backgroundColor: OffBeatColors.ink,
        foregroundColor: OffBeatColors.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
      ),
      cardTheme: const CardThemeData(
        color: OffBeatColors.surface,
        elevation: 0,
      ),
      listTileTheme: const ListTileThemeData(
        iconColor: OffBeatColors.textSecondary,
        textColor: OffBeatColors.textPrimary,
      ),
      sliderTheme: const SliderThemeData(
        activeTrackColor: OffBeatColors.accent,
        thumbColor: OffBeatColors.accent,
        inactiveTrackColor: OffBeatColors.surface,
      ),
      dividerColor: OffBeatColors.surface,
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

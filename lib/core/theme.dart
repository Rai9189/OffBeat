import 'dart:math' as math;

import 'package:flutter/material.dart';

/// All OffBeat brand colors live here.
///
/// "Hi-Fi": warm graphite like the front of an amplifier, ivory text, the
/// amber of a VU meter's backlight, and a red peak light used only where
/// something is lost (delete) or peaks. To change the color theme later,
/// edit only this file.
abstract final class OffBeatColors {
  /// Main background ("Ink"): warm graphite.
  static const ink = Color(0xFF191714);

  /// Sidebar and player bar, one step darker than the page.
  static const panel = Color(0xFF121110);

  /// Cards, mini player and other surfaces.
  static const surface = Color(0xFF24211C);

  /// Sheets and dialogs, one step above [surface].
  static const raised = Color(0xFF2E2A24);

  /// Accent color: VU-meter amber, the logo's tile.
  static const accent = Color(0xFFF5A524);

  /// The accent before the Hi-Fi colors; saved choices of it move along.
  static const oldAccent = Color(0xFFFFB238);

  /// Peak light: delete buttons and the top of the level meter only.
  static const peak = Color(0xFFD9462E);

  /// Primary text: ivory rather than pure white, easier on the eyes at night.
  static const textPrimary = Color(0xFFEFE9DF);

  /// Secondary text (artist name, durations, hints).
  static const textSecondary = Color(0xFFA59D90);

  // Light theme.
  static const paper = Color(0xFFF5F2EC);
  static const paperSurface = Color(0xFFE8E3DA);
  static const textSecondaryOnLight = Color(0xFF675F54);

  /// Sleeves for songs without a cover: printed-ink tones, picked per song
  /// so each looks different but always the same.
  static const sleeves = [
    Color(0xFFB5452F), // brick
    Color(0xFFB8842A), // mustard
    Color(0xFF3E5C76), // slate blue
    Color(0xFF5E6B3A), // moss
    Color(0xFF6B4453), // plum
    Color(0xFF2F5D5A), // deep teal
    Color(0xFF8C6B4F), // tobacco
    Color(0xFF44464F), // graphite
  ];

  /// Text printed on a sleeve.
  static const sleeveText = Color(0xFFF4EFE6);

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

/// Corner radii, so similar things round off the same way.
abstract final class Radii {
  /// Small covers, thumbnails, badges.
  static const small = 8.0;

  /// Cards, lyrics lines, the cover on the edit screen.
  static const medium = 12.0;

  /// The big cover on Now Playing.
  static const large = 20.0;

  /// Fully round ends: search field, floating tab bar.
  static const pill = 100.0;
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
        error: dark ? OffBeatColors.peak : const Color(0xFFB3361F),
        onError: dark ? OffBeatColors.ink : Colors.white,
        surface: palette.background,
        onSurface: palette.text,
        onSurfaceVariant: palette.textSecondary,
        surfaceContainer: palette.surface,
        // Sidebar and player bar on the laptop layout.
        surfaceContainerLowest: skin == Skin.standard && dark
            ? OffBeatColors.panel
            : palette.background,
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
    final theme = _base(colors);
    // The theme's text has no sizes yet; they come from Material's geometry.
    final text = Typography.englishLike2021.merge(theme.textTheme);
    return theme.copyWith(textTheme: _text(text));
  }

  /// Plus Jakarta Sans runs large and light at Material's sizes, so text is
  /// a bit smaller and one step bolder.
  static TextTheme _text(TextTheme t) {
    TextStyle? w(TextStyle? style, FontWeight weight) =>
        style?.copyWith(fontWeight: weight);
    return t
        .copyWith(
          displayLarge: w(t.displayLarge, FontWeight.w700),
          displayMedium: w(t.displayMedium, FontWeight.w700),
          displaySmall: w(t.displaySmall, FontWeight.w700),
          headlineLarge: w(t.headlineLarge, FontWeight.w700),
          headlineMedium: w(t.headlineMedium, FontWeight.w700),
          headlineSmall: w(t.headlineSmall, FontWeight.w700),
          titleLarge: w(t.titleLarge, FontWeight.w700),
          titleMedium: w(t.titleMedium, FontWeight.w600),
          titleSmall: w(t.titleSmall, FontWeight.w600),
          bodyLarge: w(t.bodyLarge, FontWeight.w500),
          bodyMedium: w(t.bodyMedium, FontWeight.w500),
          bodySmall: w(t.bodySmall, FontWeight.w500),
          labelLarge: w(t.labelLarge, FontWeight.w600),
          labelMedium: w(t.labelMedium, FontWeight.w600),
          labelSmall: w(t.labelSmall, FontWeight.w600),
        )
        .apply(fontSizeFactor: 0.92);
  }

  // Fields carry no floating label (it would sit on the invisible top
  // edge); forms put their labels above the field instead.
  static OutlineInputBorder _fieldBorder(BorderSide side) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(Radii.medium),
    borderSide: side,
  );

  static ThemeData _base(ColorScheme colors) {
    return ThemeData(
      useMaterial3: true,
      fontFamily: 'PlusJakartaSans',
      colorScheme: colors,
      scaffoldBackgroundColor: colors.surface,
      appBarTheme: AppBarTheme(
        backgroundColor: colors.surface,
        foregroundColor: colors.onSurface,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
      ),
      // Filled fields without a frame; the accent shows while typing.
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colors.surfaceContainer,
        border: _fieldBorder(BorderSide.none),
        enabledBorder: _fieldBorder(BorderSide.none),
        focusedBorder: _fieldBorder(
          BorderSide(color: colors.primary, width: 2),
        ),
        errorBorder: _fieldBorder(BorderSide(color: colors.error)),
        focusedErrorBorder: _fieldBorder(
          BorderSide(color: colors.error, width: 2),
        ),
      ),
      // A bit slimmer than Material's 80, with a light accent pill.
      navigationBarTheme: NavigationBarThemeData(
        height: 68,
        indicatorColor: colors.primary.withValues(alpha: 0.18),
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            color: states.contains(WidgetState.selected)
                ? colors.primary
                : colors.onSurfaceVariant,
          ),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: colors.surfaceContainerHigh,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.medium),
        ),
      ),
      // Floats above the mini player and navigation bar instead of
      // covering them.
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.medium),
        ),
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
      // Quiet rules: a seam between panels, not a line to look at.
      dividerTheme: DividerThemeData(color: colors.surfaceContainer),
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

/// Animation lengths that drop to zero when the phone asks for less motion
/// ("Remove animations"): `duration: context.motion(Durations.short3)`.
extension Motion on BuildContext {
  Duration motion(Duration duration) =>
      MediaQuery.disableAnimationsOf(this) ? Duration.zero : duration;
}

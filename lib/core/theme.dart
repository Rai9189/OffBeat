import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

/// All OffBeat brand colors live here.
///
/// "Phosphor": cool graphite like a mixing desk, pale text, the green of
/// an oscilloscope screen and level lights, and a red peak light used only
/// where something is lost (delete) or peaks. To change the color theme later,
/// edit only this file.
abstract final class OffBeatColors {
  /// Main background ("Ink"): cool graphite.
  static const ink = Color(0xFF141817);

  /// Sidebar and player bar, one step darker than the page.
  static const panel = Color(0xFF0F1211);

  /// Cards, mini player and other surfaces.
  static const surface = Color(0xFF1E2422);

  /// Sheets and dialogs, one step above [surface].
  static const raised = Color(0xFF27302D);

  /// Accent color: oscilloscope phosphor, the logo's tile.
  static const accent = Color(0xFF43D3A7);

  /// Accents from before Phosphor (the first orange, the Hi-Fi amber);
  /// saved choices of them move along to [accent].
  static const oldAccent = Color(0xFFFFB238);

  /// Peak light: delete buttons and the top of the level meter only.
  static const peak = Color(0xFFD9462E);

  /// Primary text: a pale green-white rather than pure white, easier on the
  /// eyes at night.
  static const textPrimary = Color(0xFFEAF0EC);

  /// Secondary text (artist name, durations, hints).
  static const textSecondary = Color(0xFF93A39C);

  // Light theme.
  static const paper = Color(0xFFF1F4F2);
  static const paperSurface = Color(0xFFE1E8E4);
  static const textSecondaryOnLight = Color(0xFF56635D);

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

  /// Accent choices in Settings. The first one is OffBeat's phosphor.
  /// Printed-ink tones that sit well on the graphite, none of them neon.
  static const accents = [
    accent,
    Color(0xFFD9583B), // brick
    Color(0xFFD4A72C), // mustard
    Color(0xFF8FA77A), // sage
    Color(0xFF6E8FB0), // slate blue
    Color(0xFFB07A98), // plum
    Color(0xFFC9B79C), // sand
    Color(0xFFEFE9DF), // ivory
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
  // Pure black, for OLED screens: the "Black" background in Look.
  amoled('Black', Brightness.dark, OffBeatColors.accent);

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
    bool seeThrough = false,
  }) {
    accent = accentFor(accent, brightness);
    final palette = _palette(skin, brightness);
    final dark = brightness == Brightness.dark;
    final primary = readableOn(accent, palette.background);
    final theme = _build(
      ColorScheme(
        brightness: brightness,
        primary: primary,
        onPrimary: _onColor(primary),
        secondary: accent,
        onSecondary: _onColor(accent),
        // Progress tracks and tonal buttons: a quiet raised gray. Left
        // unset it falls back to the accent, so a progress bar's empty part
        // looked as full as the filled part.
        secondaryContainer: Color.alphaBlend(
          palette.text.withValues(alpha: 0.16),
          palette.background,
        ),
        onSecondaryContainer: palette.text,
        // Lightened until it reads on pop-ups, the lightest dark there is.
        error: dark
            ? readableOn(
                OffBeatColors.peak,
                skin == Skin.standard ? OffBeatColors.raised : palette.surface,
              )
            : const Color(0xFFB3361F),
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
    // A picture behind every page (Look › Background): pages and their top
    // bars let it show through.
    return seeThrough
        ? theme.copyWith(
            scaffoldBackgroundColor: Colors.transparent,
            appBarTheme: theme.appBarTheme.copyWith(
              backgroundColor: Colors.transparent,
            ),
          )
        : theme;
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

  /// The accent as it shows in [brightness]: the default Phosphor green
  /// glows on dark pages but turns a dull dark green on paper, so light
  /// mode shows it as ink. Every other accent is the same in both modes.
  static Color accentFor(Color accent, Brightness brightness) =>
      brightness == Brightness.light &&
          accent.toARGB32() == OffBeatColors.accent.toARGB32()
      ? OffBeatColors.ink
      : accent;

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
      // Windows' default (a faint zoom) barely shows on a dark page, and
      // Android's newer one feels heavy there: a short fade and slide.
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: PredictiveBackPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.windows: _FadeSlideTransitions(),
          TargetPlatform.linux: _FadeSlideTransitions(),
        },
      ),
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
      // A dark pill in both modes, like the tab bar; the action in the accent.
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: OffBeatColors.ink.withValues(alpha: 0.95),
        contentTextStyle: const TextStyle(
          fontFamily: 'PlusJakartaSans',
          color: OffBeatColors.textPrimary,
          fontSize: 14,
        ),
        actionTextColor: colors.brightness == Brightness.dark
            ? colors.primary
            : OffBeatColors.accent,
        elevation: 0,
        shape: const StadiumBorder(
          side: BorderSide(color: OffBeatColors.raised),
        ),
      ),
      // Thin with round ends, like the seek bar.
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: colors.primary,
        circularTrackColor: colors.surfaceContainerHighest,
        linearTrackColor: colors.surfaceContainerHighest,
        strokeWidth: 3,
        strokeCap: StrokeCap.round,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: colors.surfaceContainerHigh,
      ),
      cardTheme: CardThemeData(color: colors.surfaceContainer, elevation: 0),
      // One row height everywhere (48 for one line, like a touch target),
      // so pages don't each pick their own density.
      // No textColor: it would paint subtitles as bright as titles.
      listTileTheme: ListTileThemeData(
        iconColor: colors.onSurfaceVariant,
        subtitleTextStyle: TextStyle(
          fontFamily: 'PlusJakartaSans',
          fontSize: 14,
          color: colors.onSurfaceVariant,
        ),
        minTileHeight: 48,
        minLeadingWidth: 24,
        horizontalTitleGap: 16,
      ),
      // Picked = ivory pill with dark text (dark on light), like the
      // Library chips; the others plain grey. One look for "selected".
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected)
                ? colors.onSurface
                : colors.surfaceContainerHigh,
          ),
          foregroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected)
                ? colors.surface
                : colors.onSurface,
          ),
          textStyle: const WidgetStatePropertyAll(
            TextStyle(
              fontFamily: 'PlusJakartaSans',
              fontWeight: FontWeight.w700,
            ),
          ),
          side: const WidgetStatePropertyAll(BorderSide.none),
        ),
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

/// A page coming in fades in while it slides a little from the right,
/// slowing as it lands; the page under it dims a touch. Light enough to
/// feel smooth on a laptop.
class _FadeSlideTransitions extends PageTransitionsBuilder {
  const _FadeSlideTransitions();

  @override
  Duration get transitionDuration => const Duration(milliseconds: 280);

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final incoming = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    return FadeTransition(
      opacity: Tween(begin: 1.0, end: 0.85).animate(secondaryAnimation),
      child: FadeTransition(
        opacity: incoming,
        child: SlideTransition(
          position: Tween(
            begin: const Offset(0.03, 0),
            end: Offset.zero,
          ).animate(incoming),
          child: child,
        ),
      ),
    );
  }
}

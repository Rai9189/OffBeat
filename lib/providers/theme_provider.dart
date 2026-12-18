import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme.dart';
import '../services/storage/settings_repository.dart';
import 'database_provider.dart';
import 'player_provider.dart';
import '../widgets/cover_art.dart';

/// What is behind every page (Look › Background).
enum Backdrop {
  plain('Graphite'),
  black('Black'),
  cover('Cover'),
  photo('Photo'),
  vinyl('Vinyl'),
  grille('Speaker'),
  tape('Tape');

  const Backdrop(this.label);

  final String label;

  /// A picture or pattern: pages are see-through and always dark.
  bool get isPicture => this != plain && this != black;

  /// How dark the picture is made, so text stays readable on it.
  bool get dims => this == cover || this == photo;
}

/// Dark/light mode, background, accent color. Saved in settings.
class Appearance {
  const Appearance({
    this.mode = ThemeMode.dark,
    this.backdrop = Backdrop.plain,
    this.accent = OffBeatColors.accent,
    this.accentFromCover = false,
    this.dim = 0.6,
    this.blur = 8,
    this.photoPath,
    this.spinCover = true,
  });

  final ThemeMode mode;
  final Backdrop backdrop;
  final Color accent;
  final bool accentFromCover;

  /// 0 (as it is) to 0.9 (nearly black), over a cover or photo.
  final double dim;

  /// Blur of the photo, 0 (sharp) to 16.
  final double blur;

  /// The photo, already sized and blurred, in the app's folder.
  final String? photoPath;

  /// The mini player's round cover turns while a song plays.
  final bool spinCover;

  /// The palette: pure black for the Black background, the usual one else.
  Skin get skin => backdrop == Backdrop.black ? Skin.amoled : Skin.standard;

  /// Pictures and black are always dark; Graphite follows [mode].
  ThemeMode get themeMode => backdrop == Backdrop.plain ? mode : ThemeMode.dark;

  Appearance copyWith({
    ThemeMode? mode,
    Backdrop? backdrop,
    Color? accent,
    bool? accentFromCover,
    double? dim,
    double? blur,
    String? Function()? photoPath,
    bool? spinCover,
  }) => Appearance(
    mode: mode ?? this.mode,
    backdrop: backdrop ?? this.backdrop,
    accent: accent ?? this.accent,
    accentFromCover: accentFromCover ?? this.accentFromCover,
    dim: dim ?? this.dim,
    blur: blur ?? this.blur,
    photoPath: photoPath == null ? this.photoPath : photoPath(),
    spinCover: spinCover ?? this.spinCover,
  );

  Map<String, Object?> backdropJson() => {
    'kind': backdrop.name,
    'dim': dim,
    'blur': blur,
    'photo': photoPath,
    'spin': spinCover,
  };
}

final appearanceProvider = NotifierProvider<AppearanceNotifier, Appearance>(
  AppearanceNotifier.new,
);

class AppearanceNotifier extends Notifier<Appearance> {
  @override
  Appearance build() {
    _load();
    return const Appearance();
  }

  Future<void> _load() async {
    final settings = ref.read(settingsRepositoryProvider);
    final mode = ThemeMode.values.asNameMap()[await settings.getThemeMode()];
    final accent = await settings.getAccent();
    final fromCover = await settings.getAccentFromCover();
    final rawBackdrop = await settings.getBackdrop();
    // Before Look, the black background was the AMOLED skin.
    final oldSkin = await settings.getSkin();
    if (!ref.mounted) return;

    final saved = rawBackdrop == null
        ? const <String, Object?>{}
        : jsonDecode(rawBackdrop) as Map<String, Object?>;
    state = Appearance(
      mode: mode ?? state.mode,
      backdrop:
          Backdrop.values.asNameMap()[saved['kind']] ??
          (oldSkin == Skin.amoled.name ? Backdrop.black : Backdrop.plain),
      // A color no longer offered (the old orange and amber, the neon ones)
      // becomes the Phosphor green.
      accent:
          accent != null &&
              OffBeatColors.accents.any((c) => c.toARGB32() == accent)
          ? Color(accent)
          : state.accent,
      accentFromCover: fromCover,
      dim: (saved['dim'] as num?)?.toDouble() ?? state.dim,
      blur: (saved['blur'] as num?)?.toDouble() ?? state.blur,
      photoPath: saved['photo'] as String?,
      spinCover: saved['spin'] as bool? ?? state.spinCover,
    );
  }

  SettingsRepository get _settings => ref.read(settingsRepositoryProvider);

  Future<void> setMode(ThemeMode mode) async {
    state = state.copyWith(mode: mode);
    await _settings.setThemeMode(mode.name);
  }

  Future<void> setAccent(Color accent) async {
    state = state.copyWith(accent: accent, accentFromCover: false);
    await _settings.setAccent(accent.toARGB32());
    await _settings.setAccentFromCover(false);
  }

  Future<void> setAccentFromCover(bool enabled) async {
    state = state.copyWith(accentFromCover: enabled);
    await _settings.setAccentFromCover(enabled);
  }

  Future<void> setSpinCover(bool spin) async {
    state = state.copyWith(spinCover: spin);
    await _settings.setBackdrop(jsonEncode(state.backdropJson()));
  }

  /// Changes the background; [photoPath] with it for a new photo.
  Future<void> setBackdrop(
    Backdrop backdrop, {
    double? dim,
    double? blur,
    String? photoPath,
  }) async {
    final old = state.photoPath;
    state = state.copyWith(
      backdrop: backdrop,
      dim: dim,
      blur: blur,
      photoPath: photoPath == null ? null : () => photoPath,
    );
    // A replaced photo isn't needed any more. Only OffBeat's own copies in
    // its backdrop folder are deleted, never a file from elsewhere.
    if (photoPath != null &&
        old != null &&
        old != photoPath &&
        isOwnBackdropPhoto(old)) {
      try {
        await File(old).delete();
      } on FileSystemException {
        // Already gone.
      }
    }
    await _settings.setBackdrop(jsonEncode(state.backdropJson()));
  }
}

/// Whether [path] is one of the shown copies OffBeat made in its backdrop
/// folder (backdrop_photo.dart), so it is safe to delete.
bool isOwnBackdropPhoto(String path) {
  final parts = path.split(RegExp(r'[\\/]'));
  return parts.length >= 2 &&
      parts[parts.length - 2] == 'backdrop' &&
      RegExp(r'^backdrop-\d+\.jpg$').hasMatch(parts.last);
}

/// The main color of the playing song's cover, when "Color from cover" is
/// on. Null when it is off or the song has no cover.
final coverAccentProvider = FutureProvider<Color?>((ref) async {
  if (!ref.watch(appearanceProvider.select((a) => a.accentFromCover))) {
    return null;
  }
  final coverPath = ref.watch(
    currentSongProvider.select((song) => song.value?.coverPath),
  );
  if (coverPath == null) return null;
  try {
    final colors = await ColorScheme.fromImageProvider(
      // A small copy is enough to find the main color, and much faster.
      provider: coverImage(coverPath, width: 64),
      brightness: Brightness.dark,
      // Stays closest to the cover's own color.
      dynamicSchemeVariant: DynamicSchemeVariant.fidelity,
    );
    return colors.primary;
  } catch (_) {
    return null;
  }
});

/// "Reduce blur" in Settings › Performance: glass turns solid and lyrics
/// stop blurring, which is lighter work for slower phones.
final reduceBlurProvider = NotifierProvider<ReduceBlur, bool>(ReduceBlur.new);

class ReduceBlur extends Notifier<bool> {
  @override
  bool build() {
    ref.read(settingsRepositoryProvider).getReduceBlur().then((on) {
      if (ref.mounted) state = on;
    });
    return false;
  }

  Future<void> set(bool enabled) async {
    state = enabled;
    await ref.read(settingsRepositoryProvider).setReduceBlur(enabled);
  }
}

/// Animations off inside the app, whatever Windows or Android are set to.
final reduceMotionProvider = NotifierProvider<ReduceMotion, bool>(
  ReduceMotion.new,
);

class ReduceMotion extends Notifier<bool> {
  @override
  bool build() {
    ref.read(settingsRepositoryProvider).getReduceMotion().then((on) {
      if (ref.mounted) state = on;
    });
    return false;
  }

  Future<void> set(bool enabled) async {
    state = enabled;
    await ref.read(settingsRepositoryProvider).setReduceMotion(enabled);
  }
}

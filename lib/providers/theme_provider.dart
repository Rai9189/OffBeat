import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme.dart';
import 'database_provider.dart';
import 'player_provider.dart';
import '../widgets/cover_art.dart';

typedef Appearance = ({
  ThemeMode mode,
  Skin skin,
  Color accent,
  bool accentFromCover,
});

/// Dark/light mode, skin and accent color. Saved in settings.
final appearanceProvider = NotifierProvider<AppearanceNotifier, Appearance>(
  AppearanceNotifier.new,
);

class AppearanceNotifier extends Notifier<Appearance> {
  @override
  Appearance build() {
    _load();
    return (
      mode: ThemeMode.dark,
      skin: Skin.standard,
      accent: OffBeatColors.accent,
      accentFromCover: false,
    );
  }

  Future<void> _load() async {
    final settings = ref.read(settingsRepositoryProvider);
    final mode = ThemeMode.values.asNameMap()[await settings.getThemeMode()];
    final skin = Skin.values.asNameMap()[await settings.getSkin()];
    final accent = await settings.getAccent();
    final fromCover = await settings.getAccentFromCover();
    if (!ref.mounted) return;
    state = (
      mode: mode ?? state.mode,
      skin: skin ?? state.skin,
      // The old default orange becomes the Hi-Fi amber.
      accent: accent == null || accent == OffBeatColors.oldAccent.toARGB32()
          ? state.accent
          : Color(accent),
      accentFromCover: fromCover,
    );
  }

  Future<void> setMode(ThemeMode mode) async {
    state = (
      mode: mode,
      skin: state.skin,
      accent: state.accent,
      accentFromCover: state.accentFromCover,
    );
    await ref.read(settingsRepositoryProvider).setThemeMode(mode.name);
  }

  /// Switching skins also picks the skin's own accent.
  Future<void> setSkin(Skin skin) async {
    state = (
      mode: state.mode,
      skin: skin,
      accent: skin.accent,
      accentFromCover: state.accentFromCover,
    );
    final settings = ref.read(settingsRepositoryProvider);
    await settings.setSkin(skin.name);
    await settings.setAccent(skin.accent.toARGB32());
  }

  Future<void> setAccent(Color accent) async {
    state = (
      mode: state.mode,
      skin: state.skin,
      accent: accent,
      accentFromCover: state.accentFromCover,
    );
    await ref.read(settingsRepositoryProvider).setAccent(accent.toARGB32());
  }

  Future<void> setAccentFromCover(bool enabled) async {
    state = (
      mode: state.mode,
      skin: state.skin,
      accent: state.accent,
      accentFromCover: enabled,
    );
    await ref.read(settingsRepositoryProvider).setAccentFromCover(enabled);
  }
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

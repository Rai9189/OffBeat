import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/sound_effects.dart';
import 'database_provider.dart';
import 'player_provider.dart';

/// The equalizer and bass boost the user chose. Saved in settings and put
/// on the player again whenever it gets a new audio session.
class SoundSettings {
  const SoundSettings({
    this.equalizer = false,
    this.preset,
    this.bands = const [],
    this.bass = 0,
  });

  final bool equalizer;

  /// The phone's equalizer preset in use, or null after moving a band.
  final int? preset;

  /// Band levels in millibels; empty until the equalizer was attached once.
  final List<int> bands;

  /// Bass boost from 0 (off) to 1000; raises the equalizer's low bands.
  final int bass;

  SoundSettings copyWith({
    bool? equalizer,
    int? Function()? preset,
    List<int>? bands,
    int? bass,
  }) => SoundSettings(
    equalizer: equalizer ?? this.equalizer,
    preset: preset == null ? this.preset : preset(),
    bands: bands ?? this.bands,
    bass: bass ?? this.bass,
  );

  Map<String, Object?> toJson() => {
    'equalizer': equalizer,
    'preset': preset,
    'bands': bands,
    'bass': bass,
  };

  factory SoundSettings.fromJson(Map<String, Object?> json) => SoundSettings(
    equalizer: json['equalizer'] as bool? ?? false,
    preset: json['preset'] as int?,
    bands: (json['bands'] as List?)?.cast<int>() ?? const [],
    bass: json['bass'] as int? ?? 0,
  );
}

/// Bands at or below this frequency get the bass boost.
const bassBoostMaxHz = 250;

/// The levels the equalizer really plays: the user's bands (flat while the
/// equalizer is off) with the bass boost added to the low bands.
List<int> effectiveBands(SoundSettings sound, EqualizerInfo eq) => [
  for (final (band, hz) in eq.frequencies.indexed)
    ((sound.equalizer && band < sound.bands.length ? sound.bands[band] : 0) +
            (hz <= bassBoostMaxHz ? eq.maxLevel * sound.bass ~/ 1000 : 0))
        .clamp(eq.minLevel, eq.maxLevel),
];

/// The phone's equalizer, after putting the saved settings on the player's
/// audio session. Null on Windows, on phones without one and before a song
/// is loaded. Watched by HomeScreen, so the sound is right from the start.
final soundEffectsProvider = StreamProvider<EqualizerInfo?>((ref) {
  if (!Platform.isAndroid) return Stream.value(null);
  final notifier = ref.read(soundSettingsProvider.notifier);
  final handler = ref.watch(audioHandlerProvider);
  EqualizerInfo? attached;

  // When a song starts, Android moves the effects to a new output without
  // starting them, and Samsung's SoundAlive resets the equalizer; put the
  // settings back once that is over.
  final starts = handler.playerStateStream
      .map((state) => state.playing)
      .distinct()
      .where((playing) => playing)
      .listen((_) {
        Future<void>.delayed(const Duration(seconds: 1), () {
          // A failure here only means the sound stays as Android left it.
          if (ref.mounted && attached != null) {
            notifier.applyAll(attached!).ignore();
          }
        });
      });
  ref.onDispose(starts.cancel);

  return handler.androidAudioSessionIdStream
      .where((id) => id != null)
      .distinct()
      .asyncMap((id) async {
        final eq = attached = await attachEqualizer(id!);
        if (eq != null) await notifier.applyAll(eq);
        return eq;
      });
});

final soundSettingsProvider = NotifierProvider<SoundNotifier, SoundSettings>(
  SoundNotifier.new,
);

class SoundNotifier extends Notifier<SoundSettings> {
  Future<void>? _loaded;

  @override
  SoundSettings build() {
    _loaded = _load();
    return const SoundSettings();
  }

  Future<void> _load() async {
    final raw = await ref.read(settingsRepositoryProvider).getSoundEffects();
    if (raw == null || !ref.mounted) return;
    state = SoundSettings.fromJson(jsonDecode(raw) as Map<String, Object?>);
  }

  /// Puts the saved settings on the equalizer [eq] describes.
  Future<void> applyAll(EqualizerInfo eq) async {
    await _loaded;
    // Bands saved for another equalizer don't fit; start from its own.
    if (state.bands.length != eq.frequencies.length) {
      state = state.copyWith(bands: eq.levels, preset: () => null);
    }
    // Samsung's equalizer skips a band set to the level it already has, and
    // after Android moves it to a new output that leaves the old filters on.
    // Moving each band by 1 mB first makes the real level go through.
    for (final (band, level) in effectiveBands(state, eq).indexed) {
      await setBandLevel(band, level > eq.minLevel ? level - 1 : level + 1);
    }
    await _apply(eq);
  }

  Future<void> setEqualizer(bool enabled) =>
      _change(state.copyWith(equalizer: enabled));

  Future<void> setBand(int band, int level) => _change(
    state.copyWith(bands: [...state.bands]..[band] = level, preset: () => null),
  );

  Future<void> usePreset(int preset) async {
    if (_equalizer == null) return;
    final bands = await equalizerPresetLevels(preset);
    await _change(state.copyWith(preset: () => preset, bands: bands));
  }

  Future<void> setBass(int strength) => _change(state.copyWith(bass: strength));

  EqualizerInfo? get _equalizer => ref.read(soundEffectsProvider).value;

  /// Shows [next] at once, puts it on the player, then saves it.
  Future<void> _change(SoundSettings next) async {
    final switching = _isOn(next) != _isOn(state);
    state = next;
    // Only switch it off and on again when that changes: it clicks.
    if (_equalizer case final eq?) await _apply(eq, switching: switching);
    await ref
        .read(settingsRepositoryProvider)
        .setSoundEffects(jsonEncode(next.toJson()));
  }

  Future<void> _apply(EqualizerInfo eq, {bool switching = true}) async {
    for (final (band, level) in effectiveBands(state, eq).indexed) {
      await setBandLevel(band, level);
    }
    if (switching) await setEqualizerEnabled(_isOn(state));
  }

  /// Bass boost needs the equalizer on, even with the Equalizer switch off.
  static bool _isOn(SoundSettings sound) => sound.equalizer || sound.bass > 0;
}

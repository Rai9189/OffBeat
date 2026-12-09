import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/mpv_equalizer.dart';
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

/// The equalizer, after putting the saved settings on it: the phone's on
/// the player's audio session (null on phones without one and before a
/// song is loaded), or the laptop's in mpv. Watched by HomeScreen, so the
/// sound is right from the start.
final soundEffectsProvider = StreamProvider<EqualizerInfo?>((ref) {
  if (Platform.isWindows) {
    ref
        .read(soundSettingsProvider.notifier)
        .applyAll(MpvEqualizer.info)
        .ignore();
    return Stream.value(MpvEqualizer.info);
  }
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
    if (_isMpv(eq)) return _apply(eq);
    // Samsung's equalizer skips a band set to the level it already has, and
    // after Android moves it to a new output that leaves the old filters on.
    // Moving each band by 1 mB first makes the real level go through.
    for (final (band, level) in effectiveBands(state, eq).indexed) {
      await setBandLevel(band, level > eq.minLevel ? level - 1 : level + 1);
    }
    _applied = null;
    await _apply(eq);
    // Always on: "off" is flat bands, which sound the same, because
    // switching the effect itself clicks.
    await setEqualizerEnabled(true);
  }

  Future<void> setEqualizer(bool enabled) =>
      _change(state.copyWith(equalizer: enabled));

  Future<void> setBand(int band, int level) => _change(
    state.copyWith(bands: [...state.bands]..[band] = level, preset: () => null),
  );

  Future<void> usePreset(int preset) async {
    final eq = _equalizer;
    if (eq == null) return;
    final bands = _isMpv(eq)
        ? MpvEqualizer.presetLevels[preset]
        : await equalizerPresetLevels(preset);
    await _change(state.copyWith(preset: () => preset, bands: bands));
  }

  Future<void> setBass(int strength) => _change(state.copyWith(bass: strength));

  /// Flat bands and no bass boost.
  Future<void> reset() => _change(
    state.copyWith(
      bands: List.filled(state.bands.length, 0),
      bass: 0,
      preset: () => null,
    ),
  );

  EqualizerInfo? get _equalizer => ref.read(soundEffectsProvider).value;

  /// The laptop's equalizer, rather than the phone's.
  static bool _isMpv(EqualizerInfo eq) => identical(eq, MpvEqualizer.info);

  /// Shows [next] at once, puts it on the player, then saves it.
  Future<void> _change(SoundSettings next) async {
    state = next;
    if (_equalizer case final eq?) await _apply(eq);
    await ref
        .read(settingsRepositoryProvider)
        .setSoundEffects(jsonEncode(next.toJson()));
  }

  /// The band levels last put on the equalizer.
  List<int>? _applied;

  /// Puts the current settings on [eq]. A big jump (switching on or off, a
  /// preset) is eased in over about 100 ms: a sudden one clicks.
  Future<void> _apply(EqualizerInfo eq) async {
    final target = effectiveBands(state, eq);
    // mpv sets its whole filter chain again for each change: no easing.
    if (_isMpv(eq)) return mpvEqualizer.setLevels(target);
    // Unknown (a new session, after the nudge in applyAll): set every band.
    final known = _applied;
    final from = known != null && known.length == target.length ? known : null;
    _applied = target;
    final steps = from == null ? 1 : rampSteps(from, target);
    for (var step = 1; step <= steps; step++) {
      for (final (band, level) in target.indexed) {
        final start = from?[band];
        if (start == level) continue;
        await setBandLevel(
          band,
          start == null ? level : start + (level - start) * step ~/ steps,
        );
      }
      if (step < steps) await Future<void>.delayed(_rampStep);
    }
  }

  static const _rampStep = Duration(milliseconds: 16);
}

/// How many steps to move the bands from [from] to [to] in: one for small
/// changes (dragging a slider), up to six for a jump of 3 dB or more.
int rampSteps(List<int> from, List<int> to) {
  var biggest = 0;
  for (var i = 0; i < from.length; i++) {
    final change = (to[i] - from[i]).abs();
    if (change > biggest) biggest = change;
  }
  return biggest < 300 ? 1 : 6;
}

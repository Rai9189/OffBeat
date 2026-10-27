import 'package:flutter/services.dart';

/// Talks to SoundEffects.kt: the equalizer on the player's audio session.
/// Android only.
const _channel = MethodChannel('offbeat/sound');

typedef EqualizerInfo = ({
  int minLevel,
  int maxLevel,
  List<int> frequencies,
  List<int> levels,
  List<String> presets,
});

/// Puts the equalizer on the player's audio [session]. Null when the phone
/// has no equalizer.
Future<EqualizerInfo?> attachEqualizer(int session) async {
  final eq = await _channel.invokeMapMethod<String, Object?>('attach', {
    'session': session,
  });
  if (eq == null) return null;
  return (
    minLevel: eq['minLevel'] as int,
    maxLevel: eq['maxLevel'] as int,
    frequencies: (eq['frequencies'] as List).cast<int>(),
    levels: (eq['levels'] as List).cast<int>(),
    presets: (eq['presets'] as List).cast<String>(),
  );
}

Future<void> setEqualizerEnabled(bool enabled) =>
    _channel.invokeMethod('setEqualizer', {'enabled': enabled});

/// [level] is in millibels, between the equalizer's min and max level.
Future<void> setBandLevel(int band, int level) =>
    _channel.invokeMethod('setBandLevel', {'band': band, 'level': level});

/// The band levels of one of the phone's equalizer presets.
Future<List<int>> equalizerPresetLevels(int preset) async =>
    (await _channel.invokeListMethod<int>('presetLevels', {'preset': preset}))!;

import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';

import 'sound_effects.dart';

/// The laptop's equalizer: ffmpeg's `equalizer` filter in mpv's audio
/// filter chain (`af`), on every player media_kit makes. Windows only.
///
/// This libmpv can't change a running filter (`af-command` fails), so each
/// change sets the whole chain again. media_kit also sets the whole chain
/// for speed and pitch (`scaletempo`), dropping ours: we watch `af` and add
/// ours back at the end.
class MpvEqualizer {
  /// The same five bands as most phones (Hz), so saved levels carry over.
  static const frequencies = [60, 230, 910, 3600, 14000];

  /// Band limits in millibels.
  static const minLevel = -1500, maxLevel = 1500;

  /// Android's own presets, so they sound alike on the phone and laptop.
  static const presetNames = [
    'Normal',
    'Classical',
    'Dance',
    'Flat',
    'Folk',
    'Heavy Metal',
    'Hip Hop',
    'Jazz',
    'Pop',
    'Rock',
  ];
  static const presetLevels = [
    [300, 0, 0, 0, 300],
    [500, 300, -200, 400, 400],
    [600, 0, 200, 400, 100],
    [0, 0, 0, 0, 0],
    [300, 0, 0, 200, -100],
    [400, 100, 900, 300, 0],
    [500, 300, 0, 100, 300],
    [400, 200, -200, 200, 500],
    [-100, 200, 500, 100, -200],
    [500, 300, -100, 300, 500],
  ];

  /// What the Sound sheet shows for this equalizer.
  static const EqualizerInfo info = (
    minLevel: minLevel,
    maxLevel: maxLevel,
    frequencies: frequencies,
    levels: [0, 0, 0, 0, 0],
    presets: presetNames,
  );

  final _players = <NativePlayer>[];
  String _filter = '';

  /// Called by just_audio_media_kit for each new player.
  void attach(Player player) {
    if (player.platform case final NativePlayer native) {
      _players.add(native);
      _watch(native);
    }
  }

  Future<void> _watch(NativePlayer player) async {
    try {
      await player.observeProperty('af', (_) => _fix(player));
      await _fix(player);
    } catch (error) {
      _players.remove(player); // Already disposed.
    }
  }

  /// Plays [levels] (millibels, one per band) from now on.
  Future<void> setLevels(List<int> levels) async {
    final filter = equalizerFilter(levels);
    if (filter == _filter) return;
    _filter = filter;
    for (final player in [..._players]) {
      try {
        await _fix(player);
      } catch (error) {
        _players.remove(player);
      }
    }
  }

  /// Gives [player] its [speed] and [pitch] as it opens a file, equalizer
  /// included. media_kit's own setRate and setPitch wait for an answer that
  /// only comes after the file is open: used there, mpv stops for good.
  Future<void> setSound(NativePlayer player, double speed, double pitch) async {
    final scale = (speed / pitch).toStringAsFixed(8);
    await player.setProperty('audio-pitch-correction', 'no');
    await player.setProperty('speed', '$pitch');
    await player.setProperty(
      'af',
      withEqualizer('scaletempo:scale=$scale', _filter),
    );
    // What those would have told the rest of media_kit.
    player.state = player.state.copyWith(rate: speed, pitch: pitch);
    // ignore: invalid_use_of_protected_member
    player.rateController.add(speed);
    // ignore: invalid_use_of_protected_member
    player.pitchController.add(pitch);
  }

  /// Puts our filter back if the chain lost it or has an old one.
  Future<void> _fix(NativePlayer player) async {
    final af = await player.getProperty('af');
    final next = withEqualizer(af, _filter);
    if (next != af) await player.setProperty('af', next);
  }
}

/// The one equalizer every player shares.
final mpvEqualizer = MpvEqualizer();

const _label = '@offbeat-eq';

/// The filters for [levels] in millibels; empty when every band is flat.
/// ffmpeg's equalizer only takes planar samples, and this libmpv has no
/// `aresample` to convert by itself, so mpv's `format` converts first.
///
/// mpv rewrites the `lavfi` part when it hands `af` back, but keeps labels
/// as they are, so the label carries the levels: it tells whether the chain
/// already has these.
@visibleForTesting
String equalizerFilter(List<int> levels) {
  final bands = [
    for (final (band, level) in levels.indexed)
      if (level != 0 && band < MpvEqualizer.frequencies.length)
        'equalizer=f=${MpvEqualizer.frequencies[band]}:t=o:w=2'
            ':g=${(level / 100).toStringAsFixed(2)}',
  ];
  if (bands.isEmpty) return '';
  final id = levels.map((l) => l < 0 ? 'm${-l}' : '$l').join('_');
  return '$_label-$id-f:format=format=floatp,'
      '$_label-$id:lavfi=[${bands.join(',')}]';
}

/// The chain [af] with [filter] as its equalizer (always last), in place
/// of any other. [af] itself when it already has [filter].
@visibleForTesting
String withEqualizer(String af, String filter) {
  final ours = af.indexOf(_label);
  if (filter.isNotEmpty &&
      ours >= 0 &&
      af.startsWith(filter.substring(0, filter.indexOf(':') + 1), ours)) {
    return af;
  }
  var rest = ours < 0 ? af : af.substring(0, ours);
  if (rest.endsWith(',')) rest = rest.substring(0, rest.length - 1);
  if (filter.isEmpty) return rest;
  return rest.isEmpty ? filter : '$rest,$filter';
}

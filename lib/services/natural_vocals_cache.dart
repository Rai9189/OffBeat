import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import 'karaoke.dart';
import 'mp4_flatten.dart';
import 'natural_vocals.dart';

/// How a song is to sound: its notes moved by [semitones], its voice's
/// colour by [formant], and with [keepVoice] the singer keeps their own
/// voice while the notes move.
@immutable
class VocalSettings {
  const VocalSettings({
    this.semitones = 0,
    this.formant = 0,
    this.keepVoice = true,
  });

  final double semitones;
  final double formant;
  final bool keepVoice;

  /// Nothing to change: the song plays as it is.
  bool get isNone => semitones == 0 && formant == 0;

  /// For file names: the same settings, the same name.
  String get key =>
      'p${semitones.toStringAsFixed(1)}'
      'f${formant.toStringAsFixed(1)}${keepVoice ? 'k' : 'n'}';

  @override
  bool operator ==(Object other) =>
      other is VocalSettings &&
      other.semitones == semitones &&
      other.formant == formant &&
      other.keepVoice == keepVoice;

  @override
  int get hashCode => Object.hash(semitones, formant, keepVoice);
}

/// Turns songs into 16-bit .wav files and back into .m4a: the
/// "offbeat/decode" channel (windows/runner/decode.cpp, VocalCodec.kt).
class AudioCodec {
  const AudioCodec();

  static const _channel = MethodChannel('offbeat/decode');

  Future<void> toWav(String from, String to) async {
    // Windows can't read a fragmented .m4a: put together first (as karaoke).
    final whole = '$to-whole.m4a';
    final flat = Platform.isWindows && await _flatten(from, whole);
    try {
      await _channel.invokeMethod('toWav', {
        'from': flat ? whole : from,
        'to': to,
      });
    } finally {
      if (flat) await _delete(whole);
    }
  }

  Future<void> toM4a(String from, String to) =>
      _channel.invokeMethod('toM4a', {'from': from, 'to': to});
}

/// [flattenMp4File] in an isolate. Top-level, so the closure carries only
/// the two paths.
Future<bool> _flatten(String from, String to) =>
    Isolate.run(() => flattenMp4File(from, to));

Future<void> _delete(String path) async {
  try {
    await File(path).delete();
  } on FileSystemException {
    // Not there.
  }
}

/// Songs with natural vocals: decoded, shifted (natural_vocals.dart) and
/// encoded again as .m4a, then kept in [cache] so each song and setting is
/// made only once, up to [limit] bytes (the songs played longest ago
/// go first). Work files go in [work] and are deleted along the way.
class NaturalVocalsCache {
  NaturalVocalsCache({
    required this.cache,
    required this.work,
    this.codec = const AudioCodec(),
    this.shifter = _run,
    this.limit = 300 << 20,
  });

  final Directory cache;
  final Directory work;
  final AudioCodec codec;

  /// Runs a shift; tests put their own.
  final Future<bool> Function(VocalShift shift, void Function(double) progress)
  shifter;

  static Future<bool> _run(VocalShift shift, void Function(double) progress) =>
      shift.run(progress: progress);

  /// Bytes the cache may take: 300 MB is about 50 songs of 4 minutes
  /// (192 kbps AAC).
  final int limit;

  /// Work under way, by the file it makes, with the [_stops] it began
  /// under: asked again, the same work is waited for, unless it was stopped
  /// since (then it is made again once that work has given up).
  final _work = <String, ({int stops, Future<String?> made})>{};
  final _shifts = <VocalShift>{};

  /// Goes up with each [stop], so work started before it gives up.
  int _stops = 0;

  /// The song at [path] as [settings] say, made if needed; [path] itself
  /// when there is nothing to change. [progress] goes from 0 to 1 while it
  /// is made. Null when [stop] was called first.
  Future<String?> make(
    String path,
    VocalSettings settings, {
    void Function(double progress)? progress,
  }) async {
    if (settings.isNone) return path;
    await cache.create(recursive: true);
    await work.create(recursive: true);
    final stat = await File(path).stat();
    final key = KaraokeFiles.keyFor(path, stat.size, stat.modified);
    final kept = p.join(cache.path, '$key-${settings.key}.m4a');
    if (await File(kept).exists()) {
      // Played now: the last to go from the cache.
      await File(kept).setLastModified(DateTime.now()).catchError((_) {});
      return kept;
    }
    final running = _work[kept];
    if (running != null && running.stops == _stops) return running.made;
    final stops = _stops;
    final made = () async {
      // Stopped work still holds its files: let it clear them first.
      await running?.made.catchError((Object _) => null);
      return _make(path, kept, settings, progress, stops);
    }();
    _work[kept] = (stops: stops, made: made);
    made.whenComplete(() {
      if (_work[kept]?.made == made) _work.remove(kept);
    }).ignore();
    return made;
  }

  Future<String?> _make(
    String path,
    String kept,
    VocalSettings settings,
    void Function(double)? progress,
    int stops,
  ) async {
    bool stopped() => _stops != stops;
    if (stopped()) return null;
    // Made meanwhile by work that wasn't stopped.
    if (await File(kept).exists()) return kept;
    final base = p.join(work.path, p.basenameWithoutExtension(kept));
    final decoded = '$base.wav';
    final shifted = '$base-shifted.wav';
    final part = '$kept.part';
    try {
      progress?.call(0);
      await codec.toWav(path, decoded);
      if (stopped()) return null;
      progress?.call(0.2);

      final shift = VocalShift(
        from: decoded,
        to: shifted,
        semitones: settings.semitones,
        formant: settings.formant,
        keepVoice: settings.keepVoice,
      );
      _shifts.add(shift);
      final bool done;
      try {
        if (stopped()) shift.stop();
        done = await shifter(shift, (f) => progress?.call(0.2 + f * 0.7));
      } finally {
        _shifts.remove(shift);
      }
      if (!done || stopped()) return null;
      await _delete(decoded);

      await codec.toM4a(shifted, part);
      if (stopped()) return null;
      await File(part).rename(kept);
      progress?.call(1);
      await _trimCache(keep: kept);
      return kept;
    } finally {
      await _delete(decoded);
      await _delete(shifted);
      await _delete(part);
    }
  }

  /// Stops all songs being made; their [make] gives null.
  void stop() {
    _stops++;
    for (final shift in _shifts) {
      shift.stop();
    }
  }

  /// Leftovers of a run that ended mid-way (the app closed).
  Future<void> clearWork() async {
    if (await work.exists()) await work.delete(recursive: true);
  }

  /// Deletes the songs played longest ago, past [limit]; never [keep].
  Future<void> _trimCache({required String keep}) async {
    final files = [
      await for (final file in cache.list())
        if (file is File && file.path.endsWith('.m4a')) file,
    ];
    final stats = {for (final file in files) file: await file.stat()};
    files.sort((a, b) => stats[b]!.modified.compareTo(stats[a]!.modified));
    var size = 0;
    for (final file in files) {
      size += stats[file]!.size;
      if (size > limit && file.path != keep) {
        await file.delete().catchError((_) => file); // Maybe playing.
      }
    }
  }
}

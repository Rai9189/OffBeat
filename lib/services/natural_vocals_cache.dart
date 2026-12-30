import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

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

  /// Whether the singer's voice is kept or moved apart from the notes:
  /// taking the singer apart from the music keeps the instruments clean.
  bool get changesVoice => formant != 0 || (semitones != 0 && keepVoice);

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

/// Takes the singer apart from the music, so the voice's colour can move
/// while the music keeps its own (karaoke's model, on the laptop).
abstract interface class VocalSeparator {
  /// Whether it can be used now for the song at [path] (the laptop's model
  /// is there; the phone has the song's parts).
  Future<bool> ready(String path);

  /// A 16-bit .wav of the song at [path] without the singer, with the
  /// same samples as the song decoded. [progress] goes from 0 to 1.
  Future<String> music(String path, void Function(double progress) progress);

  /// That .wav when it was made before, else null.
  Future<String?> made(String path);

  /// The song as a .wav with the same samples as [music], when that isn't
  /// the song decoded: the phone's music comes from the laptop, whose
  /// decoder starts songs a moment apart from the phone's. Else null.
  Future<String?> song(String path);

  /// Stops taking [path] apart; its [music] then fails.
  Future<void> cancel(String path);

  /// Done for now: frees what it holds.
  Future<void> done();
}

/// The singer alone: [song] less [music] (16-bit .wav files with a 44-byte
/// header and the same samples), written to [to]. Streamed in small blocks in
/// an isolate so full-song byte arrays never sit in memory.
Future<void> vocalsOnly(String song, String music, String to) =>
    Isolate.run(() => _streamCombineWav(song, music, to, subtractSamples));

/// [vocals] and [music] played together, written to [to].
Future<void> playedTogether(String vocals, String music, String to) =>
    Isolate.run(() => _streamCombineWav(vocals, music, to, addSamples));

void _streamCombineWav(
  String aPath,
  String bPath,
  String toPath,
  void Function(Int16List a, Int16List b) combine,
) {
  const headerBytes = 44;
  const chunkBytes = 64 * 1024;
  final aFile = File(aPath).openSync();
  final bFile = File(bPath).openSync();
  final outFile = File(toPath).openSync(mode: FileMode.write);
  try {
    final header = aFile.readSync(headerBytes);
    outFile.writeFromSync(header);
    if (header.length < headerBytes) return;
    bFile.setPositionSync(
      bFile.lengthSync() >= headerBytes ? headerBytes : bFile.lengthSync(),
    );
    final aBuf = Uint8List(chunkBytes);
    final bBuf = Uint8List(chunkBytes);
    while (true) {
      final aGot = aFile.readIntoSync(aBuf);
      if (aGot <= 0) break;
      var bGot = 0;
      while (bGot < aGot) {
        final r = bFile.readIntoSync(bBuf, bGot, aGot);
        if (r <= 0) break;
        bGot += r;
      }
      final samples = (aGot < bGot ? aGot : bGot) ~/ 2;
      if (samples > 0) {
        combine(
          aBuf.buffer.asInt16List(0, samples),
          bBuf.buffer.asInt16List(0, samples),
        );
      }
      outFile.writeFromSync(aBuf, 0, aGot);
    }
    outFile.flushSync();
  } finally {
    aFile.closeSync();
    bFile.closeSync();
    outFile.closeSync();
  }
}

/// Takes [b] from [a], in place.
@visibleForTesting
void subtractSamples(Int16List a, Int16List b) {
  final n = a.length < b.length ? a.length : b.length;
  for (var i = 0; i < n; i++) {
    a[i] = (a[i] - b[i]).clamp(-32768, 32767);
  }
}

/// Adds [b] to [a], in place.
@visibleForTesting
void addSamples(Int16List a, Int16List b) {
  final n = a.length < b.length ? a.length : b.length;
  for (var i = 0; i < n; i++) {
    a[i] = (a[i] + b[i]).clamp(-32768, 32767);
  }
}

/// A song being taken apart.
class _Split {
  late final Future<String> music;

  /// Told how far it is: the last to ask for it.
  void Function(double)? progress;
  double done = 0;
  bool cancelled = false;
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
    this.live = _asIs,
    this.separator,
    this.limit = 300 << 20,
  });

  final Directory cache;
  final Directory work;
  final AudioCodec codec;

  /// When there is one and the voice's colour moves, only the singer's
  /// voice changes colour; the notes move in both. Without one (the phone,
  /// or no model yet) the whole song is moved, as before.
  final VocalSeparator? separator;

  /// Runs a shift; tests put their own.
  final Future<bool> Function(VocalShift shift, void Function(double) progress)
  shifter;

  /// The shift to run for a live one; tests put their own.
  final LiveShift Function(LiveShift shift) live;

  static LiveShift _asIs(LiveShift shift) => shift;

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

  /// Songs being taken apart by the [separator], by path. The music is the
  /// same for every setting, so a changed setting waits for the same work.
  final _splits = <String, _Split>{};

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
    // Only the singer's colour moves: a file of its own, as the song
    // sounds different from one with the whole song moved.
    final split = await splits(path, settings);
    final kept = p.join(
      cache.path,
      '$key-${settings.key}${split ? 'c' : ''}.m4a',
    );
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
      return _make(path, kept, settings, progress, stops, split: split);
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
    int stops, {
    required bool split,
  }) async {
    bool stopped() => _stops != stops;
    if (stopped()) return null;
    // Made meanwhile by work that wasn't stopped.
    if (await File(kept).exists()) return kept;
    final base = p.join(work.path, p.basenameWithoutExtension(kept));
    final decoded = '$base.wav';
    final vocals = '$base-vocals.wav';
    final vocalsShifted = '$base-vocals-shifted.wav';
    final musicShifted = '$base-music-shifted.wav';
    final shifted = '$base-shifted.wav';
    final part = '$kept.part';

    /// Shifts [from] into [to]; false when stopped. [at] and [span] place
    /// its progress within the whole.
    Future<bool> shiftFile(
      String from,
      String to, {
      required double semitones,
      required double formant,
      required bool keepVoice,
      bool voiceOnly = false,
      required double at,
      required double span,
    }) async {
      final shift = VocalShift(
        from: from,
        to: to,
        semitones: semitones,
        formant: formant,
        keepVoice: keepVoice,
        voiceOnly: voiceOnly,
      );
      _shifts.add(shift);
      try {
        if (stopped()) shift.stop();
        final done = await shifter(shift, (f) => progress?.call(at + f * span));
        return done && !stopped();
      } finally {
        _shifts.remove(shift);
      }
    }

    try {
      progress?.call(0);
      await codec.toWav(path, decoded);
      if (stopped()) return null;

      String? music;
      if (split) {
        progress?.call(0.1);
        try {
          music = await takeApart(
            path,
            (f) => progress?.call(0.1 + f * 0.4),
            wanted: () => !stopped(),
          );
        } catch (_) {
          if (stopped()) return null;
          // A mono song, or the model failed: the whole song moves, as
          // before. The file is named for that, so it is tried again later.
          return await _make(
            path,
            kept.replaceFirst(RegExp(r'c\.m4a$'), '.m4a'),
            settings,
            progress,
            stops,
            split: false,
          );
        }
        if (stopped()) return null;
      }

      if (music == null) {
        progress?.call(0.2);
        if (!await shiftFile(
          decoded,
          shifted,
          semitones: settings.semitones,
          formant: settings.formant,
          keepVoice: settings.keepVoice,
          at: 0.2,
          span: 0.7,
        )) {
          return null;
        }
      } else {
        // The singer gets the notes and the colour; the music only the
        // notes, so it keeps its own sound and stays in tune with them.
        await vocalsOnly(await separator!.song(path) ?? decoded, music, vocals);
        await _delete(decoded);
        if (!await shiftFile(
          vocals,
          vocalsShifted,
          semitones: settings.semitones,
          formant: settings.formant,
          keepVoice: settings.keepVoice,
          voiceOnly: true,
          at: 0.5,
          span: 0.25,
        )) {
          return null;
        }
        var band = music;
        if (settings.semitones != 0) {
          if (!await shiftFile(
            music,
            musicShifted,
            semitones: settings.semitones,
            formant: 0,
            keepVoice: false,
            at: 0.75,
            span: 0.15,
          )) {
            return null;
          }
          band = musicShifted;
        }
        await playedTogether(vocalsShifted, band, shifted);
      }
      await _delete(decoded);
      if (stopped()) return null;

      await codec.toM4a(shifted, part);
      if (stopped()) return null;
      await File(part).rename(kept);
      progress?.call(1);
      await _trimCache(keep: kept);
      return kept;
    } finally {
      for (final file in [
        decoded,
        vocals,
        vocalsShifted,
        musicShifted,
        shifted,
        part,
      ]) {
        await _delete(file);
      }
    }
  }

  /// The music of the song at [path], from the work under way if any.
  /// [progress] is told from now on, first how far that work is. Throws
  /// when it fails, is stopped, or is not [wanted] any more by the time it
  /// could begin.
  Future<String> takeApart(
    String path,
    void Function(double) progress, {
    bool Function()? wanted,
  }) async {
    // One given up on must end first, or its failure would be ours.
    while (_splits[path]?.cancelled ?? false) {
      await _splits[path]!.music.then((_) {}, onError: (_) {});
    }
    if (!(wanted?.call() ?? true)) throw StateError('No longer wanted');
    if (_splits[path] case final running?) {
      running.progress = progress;
      progress(running.done);
      return running.music;
    }
    final split = _splits[path] = _Split()..progress = progress;
    return split.music = () async {
      try {
        return await separator!.music(path, (f) {
          split.done = f;
          split.progress?.call(f);
        });
      } finally {
        _splits.remove(path);
        await separator!.done();
      }
    }();
  }

  /// Stops all songs being made; their [make] gives null. The song at
  /// [keepSplit] is still taken apart, for the [make] about to follow.
  void stop({String? keepSplit}) {
    _stops++;
    for (final shift in _shifts) {
      shift.stop();
    }
    for (final MapEntry(key: path, value: split) in _splits.entries) {
      if (path == keepSplit) continue;
      split.cancelled = true;
      separator?.cancel(path).ignore();
    }
  }

  /// Whether only the singer of the song at [path] will change with
  /// [settings].
  Future<bool> splits(String path, VocalSettings settings) async =>
      settings.changesVoice && (await separator?.ready(path) ?? false);

  Future<String> _keptFor(
    String path,
    VocalSettings settings, {
    required bool split,
  }) async => p.join(
    cache.path,
    '${await _key(path)}-${settings.key}${split ? 'c' : ''}.m4a',
  );

  static Future<String> _key(String path) async {
    final stat = await File(path).stat();
    return KaraokeFiles.keyFor(path, stat.size, stat.modified);
  }

  /// The song at [path] as [settings] say, if it was made before.
  Future<String?> made(String path, VocalSettings settings) async {
    final kept = await _keptFor(
      path,
      settings,
      split: await splits(path, settings),
    );
    if (!await File(kept).exists()) return null;
    await File(kept).setLastModified(DateTime.now()).catchError((_) {});
    return kept;
  }

  /// Songs decoded for [startLive], by path: kept while the song plays, so
  /// another setting starts at once.
  final _sources = <String, Future<String>>{};

  /// The singers' own pitches, as measured, by song.
  final _voices = <String, int>{};
  int _lives = 0;

  /// The song at [path] as a .wav, if already decoded for [startLive] and
  /// still on disk; null otherwise. Lets the separator reuse it instead of
  /// decoding the same song a second time.
  Future<String?> readySource(String path) async {
    final existing = _sources[path];
    if (existing == null) return null;
    try {
      final wav = await existing;
      return await File(wav).exists() ? wav : null;
    } catch (_) {
      return null;
    }
  }

  /// The song at [path] as a .wav, decoded if it isn't yet. With its
  /// [music], one with the same samples as that.
  Future<String> source(String path, {String? music}) async =>
      (music == null ? null : await separator?.song(path)) ??
      await _source(path);

  Future<String> _source(String path) => _sources[path] ??= () async {
    try {
      await work.create(recursive: true);
      final to = p.join(work.path, '${await _key(path)}-source.wav');
      await codec.toWav(path, to);
      return to;
    } catch (_) {
      _sources.remove(path);
      rethrow;
    }
  }();

  /// Starts making the song at [path] from [start] on, to be played
  /// meanwhile. With [music], only its singer changes colour.
  Future<LiveShift> startLive(
    String path,
    VocalSettings settings, {
    required Duration start,
    String? music,
  }) async {
    final song = await source(path, music: music);
    // Not made yet when the song came from the separator.
    await work.create(recursive: true);
    final shift = live(
      LiveShift(
        song: song,
        music: music,
        file: p.join(
          work.path,
          '${await _key(path)}-${settings.key}-${_lives++}-live.wav',
        ),
        start: start,
        semitones: settings.semitones,
        formant: settings.formant,
        keepVoice: settings.keepVoice,
        voicePitch: _voices[path] ?? 0,
      ),
    );
    shift.done.whenComplete(() {
      if (shift.voicePitch > 0) _voices[path] = shift.voicePitch;
    }).ignore();
    return shift;
  }

  /// Keeps [shift], once done, for the next time the song plays; returns
  /// where. [split] says it was made with the song's music.
  Future<String> keepLive(
    String path,
    VocalSettings settings,
    LiveShift shift, {
    required bool split,
  }) async {
    await cache.create(recursive: true);
    final kept = await _keptFor(path, settings, split: split);
    final part = '$kept.part';
    try {
      await codec.toM4a(shift.file, part);
      await File(part).rename(kept);
    } finally {
      await _delete(part);
    }
    await _trimCache(keep: kept);
    return kept;
  }

  /// Deletes decoded songs and songs made live, but those of [path] and
  /// the file [playing].
  Future<void> clearLive({String? path, String? playing}) async {
    _sources.removeWhere((song, _) => song != path);
    if (!await work.exists()) return;
    final source = path == null ? null : '${await _key(path)}-source.wav';
    await for (final file in work.list()) {
      final name = p.basename(file.path);
      if (name == source || p.equals(file.path, playing ?? '')) continue;
      if (name.endsWith('-live.wav') || name.endsWith('-source.wav')) {
        // Maybe still open in the player: it goes the next time.
        await _delete(file.path);
      }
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

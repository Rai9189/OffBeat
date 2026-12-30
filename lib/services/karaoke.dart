import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import 'mp4_flatten.dart';
import 'windows_curl.dart';

/// The model that hears the singer: UVR-MDX-NET-Inst_HQ_3, from Ultimate
/// Vocal Remover's model releases on GitHub. It is downloaded once, when
/// karaoke is first used, and checked against its hash.
class KaraokeModel {
  KaraokeModel(this.folder);

  /// Where it is kept (the app's support folder).
  final String folder;

  static const _name = 'UVR-MDX-NET-Inst_HQ_3.onnx';
  static const _url =
      'https://github.com/TRvlvr/model_repo/releases/download/'
      'all_public_uvr_models/$_name';
  static const _sha256 =
      '317554b07fe1ea5279a77f2b1520a41ea4b93432560c4ffd08792c30fddf9adc';

  /// Its size, for the download's progress and to tell the user.
  static const bytes = 66759214;

  String get path => p.join(folder, _name);

  Future<bool> get ready => File(path).exists();

  /// Downloads the model; [progress] goes from 0 to 1.
  Future<void> download({void Function(double progress)? progress}) async {
    await Directory(folder).create(recursive: true);
    final part = File('$path.part');
    try {
      await _get(part, progress);
    } catch (error) {
      if (!curlCanHelp(error)) rethrow;
      await curlToFile(
        _url,
        part.path,
        got: (got) => progress?.call((got / bytes).clamp(0.0, 1.0)),
      );
    }
    final sum = await sha256.bind(part.openRead()).first;
    if (sum.toString() != _sha256) {
      await part.delete();
      throw const HttpException(
        "The model didn't match its checksum, so it wasn't kept",
      );
    }
    await part.rename(path);
  }

  Future<void> _get(File part, void Function(double)? progress) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final response = await (await client.getUrl(Uri.parse(_url))).close();
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException('HTTP ${response.statusCode}');
      }
      final sink = part.openWrite();
      var got = 0;
      await sink.addStream(
        response.map((chunk) {
          got += chunk.length;
          progress?.call((got / bytes).clamp(0.0, 1.0));
          return chunk;
        }),
      );
      await sink.close();
    } finally {
      client.close();
    }
  }
}

/// Puts [vocals] (0 to 1) of the singer back into [music], in place: the
/// singer is what the song has more than the music.
@visibleForTesting
void mixVocals(Int16List song, Int16List music, double vocals) {
  final n = song.length < music.length ? song.length : music.length;
  for (var i = 0; i < n; i++) {
    music[i] = (music[i] + (song[i] - music[i]) * vocals).round().clamp(
      -32768,
      32767,
    );
  }
}

/// Writes [to]: the music at [music] with [vocals] of the singer from the
/// song at [song] (both .wav files with the same samples). Streamed in small
/// chunks inside an isolate so full-song byte arrays never sit in memory.
Future<void> writeMix(String song, String music, String to, double vocals) =>
    Isolate.run(() {
      const headerBytes = 44;
      const chunkBytes = 64 * 1024;
      final songFile = File(song).openSync();
      final musicFile = File(music).openSync();
      final outFile = File(to).openSync(mode: FileMode.write);
      try {
        final header = musicFile.readSync(headerBytes);
        outFile.writeFromSync(header);
        if (header.length < headerBytes) return;
        songFile.setPositionSync(
          songFile.lengthSync() >= headerBytes
              ? headerBytes
              : songFile.lengthSync(),
        );
        final songBuf = Uint8List(chunkBytes);
        final musicBuf = Uint8List(chunkBytes);
        while (true) {
          final mGot = musicFile.readIntoSync(musicBuf);
          if (mGot <= 0) break;
          var sGot = 0;
          while (sGot < mGot) {
            final r = songFile.readIntoSync(songBuf, sGot, mGot);
            if (r <= 0) break;
            sGot += r;
          }
          final samples = (sGot < mGot ? sGot : mGot) ~/ 2;
          if (samples > 0) {
            mixVocals(
              songBuf.buffer.asInt16List(0, samples),
              musicBuf.buffer.asInt16List(0, samples),
              vocals,
            );
          }
          outFile.writeFromSync(musicBuf, 0, mGot);
        }
        outFile.flushSync();
      } finally {
        songFile.closeSync();
        musicFile.closeSync();
        outFile.closeSync();
      }
    });

/// [flattenMp4File] in an isolate.
Future<bool> _flatten(String from, String to) =>
    Isolate.run(() => flattenMp4File(from, to));

/// Where karaoke versions come from: made here (the laptop), or put
/// together from what the laptop sent (the phone, phone_karaoke.dart).
abstract interface class KaraokeMaker {
  /// The file to play for the song at [path], with [vocals] (0 to 1) of
  /// its singer. [progress] goes from 0 to 1 when it takes a while.
  Future<String> version(
    String path,
    double vocals, {
    void Function(double progress)? progress,
  });

  /// Stops work on other songs, and deletes what only they needed.
  Future<void> keepOnly(Iterable<String> paths);

  /// Nothing to make for now: frees memory.
  Future<void> release();

  /// Deletes work left from an earlier run.
  Future<void> clear();

  /// Space the kept songs take, in bytes.
  Future<int> cacheSize();

  /// Deletes the kept songs.
  Future<void> clearCache();
}

/// Karaoke versions of songs, made on the laptop: Media Foundation decodes
/// the song (decode.cpp), the model takes the singer out (separate.cpp),
/// and some of the singer is mixed back in if wanted.
///
/// The music without the singer takes the model a while, so it is kept
/// in [cache], up to [cacheLimit] bytes (the songs played longest ago go
/// first). The rest is made again when needed, in [work].
class KaraokeFiles {
  KaraokeFiles({required this.cache, Directory? work})
    : work =
          work ??
          Directory(p.join(Directory.systemTemp.path, 'offbeat_karaoke'));

  final Directory cache;
  final Directory work;

  /// About 12 songs of 4 minutes.
  static const cacheLimit = 500 << 20;

  static const _decode = MethodChannel('offbeat/decode');
  static const _separate = MethodChannel('offbeat/separate');

  /// Progress of separations under way, by the file they make.
  static final _progress = <String, void Function(double)>{};

  static void _listen() {
    _separate.setMethodCallHandler((call) async {
      if (call.method != 'progress') return;
      final args = call.arguments as Map;
      _progress[args['to']]?.call((args['fraction'] as num).toDouble());
    });
  }

  /// Files from an earlier run, which are only made again when needed.
  Future<void> clear() async {
    if (await work.exists()) await work.delete(recursive: true);
  }

  /// Work under way, by the file it makes: asked again, the same work is
  /// waited for instead of reading a file still being written.
  final _work = <String, Future<void>>{};

  /// The song being separated, to stop it when it is no longer wanted.
  String? _separating;

  /// The model takes one song at a time; the others wait for it here.
  Future<void> _model = Future.value();
  int _queued = 0;

  /// Songs being made for the phone, which this device's own player
  /// changing songs doesn't stop.
  final _forPhone = <String, int>{};

  /// Runs [work] with the song at [path] kept from [keepOnly] and
  /// [cancel].
  Future<T> forPhone<T>(String path, Future<T> Function() work) async {
    _forPhone[path] = (_forPhone[path] ?? 0) + 1;
    _dropped.remove(path);
    try {
      return await work();
    } finally {
      final left = _forPhone[path]! - 1;
      if (left > 0) {
        _forPhone[path] = left;
      } else {
        _forPhone.remove(path);
        _dropped.remove(path);
        if (!_own.contains(path)) {
          final song = File(p.join(this.work.path, '${await _key(path)}.wav'));
          await song.delete().catchError((_) => song);
        }
      }
    }
  }

  /// Songs the phone gave up on before the model came to them.
  final _dropped = <String>{};

  /// The songs this device itself wants.
  Set<String> _own = const {};

  /// Has the model write [from] without its singer to [to]. [path] is the
  /// song it is for.
  Future<void> _runModel(
    String path, {
    required String model,
    required String from,
    required String to,
    void Function(double progress)? progress,
  }) async {
    final before = _model;
    final done = Completer<void>();
    _model = done.future;
    _queued++;
    try {
      await before;
      if (_dropped.contains(path) && !_own.contains(path)) {
        throw StateError('No longer wanted');
      }
      if (_progress.isEmpty) _listen();
      _progress[to] = progress ?? (_) {};
      _separating = path;
      await _separate.invokeMethod('separate', {
        'model': model,
        'from': from,
        'to': to,
      });
    } finally {
      _progress.remove(to);
      _separating = null;
      _queued--;
      done.complete();
    }
  }

  /// Decodes the song at [path] into [work], unless it is there.
  Future<String> decoded(String path) async {
    await work.create(recursive: true);
    final key = await _key(path);
    final decoded = p.join(work.path, '$key.wav');
    await _once(decoded, () async {
      // Windows can't read a fragmented .m4a: put together first.
      final whole = p.join(work.path, '$key-whole.m4a');
      final from = await _flatten(path, whole) ? whole : path;
      try {
        await _decode.invokeMethod('toWav', {
          'from': from,
          'to': '$decoded.part',
        });
      } finally {
        if (from == whole) {
          await File(whole).delete().catchError((_) => File(whole));
        }
      }
      await File('$decoded.part').rename(decoded);
    });
    return decoded;
  }

  /// The song at [path] with [vocals] (0 to 1) of its singer, made with
  /// the [model] if needed. [progress] tells how far the model is, the
  /// first time.
  Future<String> make(
    String path,
    double vocals, {
    required String model,
    String? sourceWav,
    void Function(double progress)? progress,
  }) async {
    await cache.create(recursive: true);
    final key = await _key(path);
    final music = p.join(cache.path, '$key.wav');
    await _once(music, () async {
      final from =
          sourceWav != null && await File(sourceWav).exists()
              ? sourceWav
              : await decoded(path);
      await _runModel(
        path,
        model: model,
        from: from,
        to: '$music.part',
        progress: progress,
      );
      await File('$music.part').rename(music);
      await _trimCache(keep: music);
    });
    // Played now: the last to go from the cache.
    await File(music).setLastModified(DateTime.now()).catchError((_) {});
    if (vocals == 0) return music;

    final song =
        sourceWav != null && await File(sourceWav).exists()
            ? sourceWav
            : await decoded(path);
    final mixed = p.join(work.path, '$key-v${(vocals * 100).round()}.wav');
    await _once(mixed, () async {
      await writeMix(song, music, '$mixed.part', vocals);
      await File('$mixed.part').rename(mixed);
    });
    return mixed;
  }

  /// The song at [path] without its singer, taken apart twice: what the
  /// model left of the singer in the music (echoes, backing vocals) goes
  /// the second time. For natural vocals, where any singer left in the
  /// music would be heard in their own voice. Kept in [cache] too.
  /// [progress] goes from 0 to 1 over both.
  Future<String> cleanMusic(
    String path, {
    required String model,
    String? sourceWav,
    void Function(double progress)? progress,
  }) async {
    if (await cleanMusicMade(path) case final made?) return made;
    final music = await make(
      path,
      0,
      model: model,
      sourceWav: sourceWav,
      progress: progress == null ? null : (f) => progress(f / 2),
    );
    final clean = p.join(cache.path, '${await _key(path)}-clean.wav');
    await _once(clean, () async {
      await _runModel(
        path,
        model: model,
        from: music,
        to: '$clean.part',
        progress: progress == null ? null : (f) => progress(0.5 + f / 2),
      );
      await File('$clean.part').rename(clean);
      await _trimCache(keep: clean);
    });
    // Played now: the last to go from the cache.
    await File(clean).setLastModified(DateTime.now()).catchError((_) {});
    return clean;
  }

  /// What [cleanMusic] made of the song at [path] before, or null.
  Future<String?> cleanMusicMade(String path) async {
    final clean = p.join(cache.path, '${await _key(path)}-clean.wav');
    if (!await File(clean).exists()) return null;
    await File(clean).setLastModified(DateTime.now()).catchError((_) {});
    return clean;
  }

  /// Runs [write], which makes [file] (written as "[file].part", then
  /// renamed), unless the file is there or already being made.
  Future<void> _once(String file, Future<void> Function() write) async {
    if (await File(file).exists()) return;
    // A block, not "=> remove": that would hand back this very work, and
    // whenComplete would wait for it forever.
    final work = _work[file] ??= write().whenComplete(() {
      _work.remove(file);
    });
    await work;
  }

  /// Stops making the other songs, and deletes their files in [work].
  Future<void> keepOnly(Iterable<String> paths) async {
    _own = paths.toSet();
    final wanted = {..._own, ..._forPhone.keys};
    if (_separating != null && !wanted.contains(_separating)) {
      await _separate.invokeMethod('cancel');
    }
    if (!await work.exists()) return;
    final keys = {for (final path in wanted) await _key(path)};
    await for (final file in work.list()) {
      final name = p.basename(file.path);
      if (!keys.any(name.startsWith) && !name.endsWith('.part')) {
        await file.delete().catchError((_) => file); // Maybe still playing.
      }
    }
  }

  /// Stops taking [path] apart, if the model is on it now; its [make]
  /// then fails.
  Future<void> cancel(String path) async {
    if (_separating == path && !_forPhone.containsKey(path)) {
      await _separate.invokeMethod('cancel');
    }
  }

  /// Stops taking [path] apart for the phone, unless this device or
  /// another phone wants it too.
  Future<void> cancelForPhone(String path) async {
    if (_forPhone[path] != 1 || _own.contains(path)) return;
    _dropped.add(path);
    if (_separating == path) await _separate.invokeMethod('cancel');
  }

  /// Frees the model's memory, when no song needs it now; it loads again
  /// for the next one.
  Future<void> release() async {
    if (_queued == 0) await _separate.invokeMethod('release');
  }

  /// Space the kept music takes, in bytes.
  Future<int> cacheSize() async {
    if (!await cache.exists()) return 0;
    var size = 0;
    await for (final file in cache.list()) {
      if (file is File) size += await file.length();
    }
    return size;
  }

  /// Deletes the kept music; the model makes it again when needed.
  Future<void> clearCache() async {
    if (!await cache.exists()) return;
    await for (final file in cache.list()) {
      if (!file.path.endsWith('.part')) {
        await file.delete().catchError((_) => file); // Maybe playing.
      }
    }
  }

  /// Deletes the music played longest ago, past [cacheLimit]; never [keep].
  Future<void> _trimCache({required String keep}) async {
    final files = [
      await for (final file in cache.list())
        if (file is File && file.path.endsWith('.wav')) file,
    ];
    final stats = {for (final file in files) file: await file.stat()};
    files.sort((a, b) => stats[b]!.modified.compareTo(stats[a]!.modified));
    var size = 0;
    for (final file in files) {
      size += stats[file]!.size;
      if (size > cacheLimit && file.path != keep) {
        await file.delete().catchError((_) => file);
      }
    }
  }

  /// Names a song's files after its path, size and time: a song edited
  /// since gets new ones.
  static Future<String> _key(String path) async {
    final stat = await File(path).stat();
    return keyFor(path, stat.size, stat.modified);
  }

  /// [_key] of the file at [path] as it is now.
  static Future<String> keyOf(String path) => _key(path);

  /// Gives the files in [dir] made for a song under [from] its new key
  /// [to], after an edit that rewrote the file but not its sound (tags,
  /// cover, lyrics, name): they would otherwise be made again, a minute or
  /// more of the model. A file the player holds open is copied instead.
  static Future<void> carryOver(Directory dir, String from, String to) async {
    if (from.isEmpty || from == to || !await dir.exists()) return;
    await for (final file in dir.list()) {
      final name = p.basename(file.path);
      if (file is! File ||
          !name.startsWith(from) ||
          name.endsWith('.part') ||
          !(name.startsWith('$from.') || name.startsWith('$from-'))) {
        continue;
      }
      final moved = p.join(dir.path, to + name.substring(from.length));
      try {
        await file.rename(moved);
      } on FileSystemException {
        await file.copy(moved).catchError((_) => file);
      }
    }
  }

  /// [_key] from the file's details; natural vocals names its files the
  /// same way (natural_vocals_cache.dart).
  static String keyFor(String path, int size, DateTime modified) {
    var hash = 0xcbf29ce484222325; // FNV-1a, stable between runs.
    for (final unit
        in '$path|$size|${modified.millisecondsSinceEpoch}'.codeUnits) {
      hash = (hash ^ unit) * 0x100000001b3;
    }
    return hash.toUnsigned(64).toRadixString(16);
  }
}

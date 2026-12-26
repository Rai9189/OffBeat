import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'karaoke.dart';
import 'natural_vocals_cache.dart';

/// Gets a song's [music] and [singer] into those two files. Completing
/// [cancelled] stops it.
typedef GetParts = Future<void> Function(
  String path, {
  required String music,
  required String singer,
  required Future<void> cancelled,
  void Function(double progress)? progress,
});

/// A song on its way from the laptop.
class _Copy {
  late final Future<void> done;
  final cancel = Completer<void>();

  /// Told how far it is: the last to ask for it.
  void Function(double progress)? progress;
}

/// Karaoke on the phone: the laptop takes songs apart and sends the music
/// and the singer as two .m4a files, which are kept in [cache] up to
/// [limit] bytes (the songs played longest ago go first). Both went
/// through the same encoder and go through the same decoder here, so they
/// stay in step, and the phone never plays them side by side: it puts them
/// together into one file, in [work].
class PhoneKaraoke implements KaraokeMaker {
  PhoneKaraoke({
    required this.cache,
    required this.work,
    required this.getParts,
    required this.limit,
    this.codec = const AudioCodec(),
  });

  final Directory cache;
  final Directory work;
  final GetParts getParts;
  final AudioCodec codec;

  /// Bytes the songs may take; asked each time, as it can be changed.
  final Future<int> Function() limit;

  /// The songs the phone is asking the laptop for.
  final _getting = <String, _Copy>{};

  /// Songs decoded lately, by key: a new voice colour or amount of vocals
  /// starts at once.
  final _decoded = <String, Future<({String song, String music})>>{};
  static const _keepDecoded = 2;

  final _mixing = <String, Future<void>>{};

  Future<({File music, File singer})> _files(String path) async {
    final key = await KaraokeFiles.keyOf(path);
    return (
      music: File(p.join(cache.path, '$key-music.m4a')),
      singer: File(p.join(cache.path, '$key-singer.m4a')),
    );
  }

  /// Whether the song at [path] is on the phone in parts.
  Future<bool> has(String path) async {
    final files = await _files(path);
    return await files.music.exists() && await files.singer.exists();
  }

  /// Gets the song's parts from the laptop, unless they are here.
  Future<void> _get(String path, void Function(double)? progress) async {
    if (await has(path)) return;
    while (_getting[path] != null) {
      final running = _getting[path]!;
      if (!running.cancel.isCompleted) {
        running.progress = progress;
        return running.done;
      }
      // Given up on: it has to clear its files first.
      await running.done.then((_) {}, onError: (_) {});
    }
    final copy = _getting[path] = _Copy()..progress = progress;
    copy.done = () async {
      await cache.create(recursive: true);
      final files = await _files(path);
      final music = File('${files.music.path}.new');
      final singer = File('${files.singer.path}.new');
      try {
        await getParts(
          path,
          music: music.path,
          singer: singer.path,
          cancelled: copy.cancel.future,
          progress: (done) => copy.progress?.call(done),
        );
        await singer.rename(files.singer.path);
        await music.rename(files.music.path);
        await trim(keep: path);
      } finally {
        for (final file in [music, singer]) {
          if (await file.exists()) await file.delete();
        }
      }
    }();
    copy.done.whenComplete(() {
      if (_getting[path] == copy) _getting.remove(path);
    }).ignore();
    return copy.done;
  }

  /// The song at [path], which [has] its parts, decoded: whole, and its
  /// music alone, with the same samples.
  Future<({String song, String music})> decoded(String path) async {
    final key = await KaraokeFiles.keyOf(path);
    if (_decoded[key] case final before?) {
      final files = await before.then<({String song, String music})?>(
        (files) => files,
        onError: (_) => null,
      );
      if (files != null &&
          await File(files.song).exists() &&
          await File(files.music).exists()) {
        if (_decoded[key] == before) {
          _decoded.remove(key);
          _decoded[key] = before; // Used last.
        }
        return files;
      }
      // Kept in the map until here: another asking meanwhile would decode
      // the song a second time, over the first one's files.
      if (_decoded[key] == before) _decoded.remove(key);
    }
    final made = _decoded[key] ??= _decode(path, key);
    while (_decoded.length > _keepDecoded) {
      final oldest = _decoded.keys.first;
      _decoded.remove(oldest)!.then((files) async {
        for (final file in [files.song, files.music]) {
          await _delete(file);
        }
      }).ignore();
    }
    return made;
  }

  Future<({String song, String music})> _decode(String path, String key) async {
    await work.create(recursive: true);
    final files = await _files(path);
    await _played(files);
    final music = p.join(work.path, '$key-music.wav');
    final singer = p.join(work.path, '$key-singer.wav');
    final song = p.join(work.path, '$key-song.wav');
    try {
      await Future.wait([
        codec.toWav(files.music.path, music),
        codec.toWav(files.singer.path, singer),
      ]);
      await playedTogether(singer, music, song);
      return (song: song, music: music);
    } finally {
      await _delete(singer);
    }
  }

  @override
  Future<String> version(
    String path,
    double vocals, {
    void Function(double progress)? progress,
  }) async {
    await _get(path, progress);
    final files = await _files(path);
    await _played(files);
    if (vocals == 0) return files.music.path;
    final key = await KaraokeFiles.keyOf(path);
    final mixed = p.join(work.path, '$key-v${(vocals * 100).round()}.wav');
    if (!await File(mixed).exists()) {
      // A block, so whenComplete doesn't wait for this very work.
      await (_mixing[mixed] ??=
          () async {
            final (:song, :music) = await decoded(path);
            await writeMix(song, music, '$mixed.part', vocals);
            await File('$mixed.part').rename(mixed);
          }().whenComplete(() {
            _mixing.remove(mixed);
          }));
    }
    return mixed;
  }

  /// Played now: the last to go from the cache.
  static Future<void> _played(({File music, File singer}) files) async {
    for (final file in [files.music, files.singer]) {
      await file.setLastModified(DateTime.now()).catchError((_) {});
    }
  }

  @override
  Future<void> keepOnly(Iterable<String> paths) async {
    final wanted = paths.toSet();
    for (final MapEntry(key: path, value: getting) in _getting.entries) {
      if (!wanted.contains(path) && !getting.cancel.isCompleted) {
        getting.cancel.complete();
      }
    }
    if (!await work.exists()) return;
    final keys = {
      for (final path in wanted)
        await KaraokeFiles.keyOf(path).catchError((_) => path),
    };
    await for (final file in work.list()) {
      final name = p.basename(file.path);
      if (RegExp(r'-v\d+\.wav$').hasMatch(name) &&
          !keys.any((key) => name.startsWith('$key-'))) {
        await _delete(file.path);
      }
    }
  }

  @override
  Future<void> release() async {}

  @override
  Future<void> clear() async {
    // Natural vocals may have begun with a song already.
    if (_decoded.isEmpty && await work.exists()) {
      await work.delete(recursive: true);
    }
    if (!await cache.exists()) return;
    // A copy cut short by the app closing.
    await for (final file in cache.list()) {
      if (!file.path.endsWith('.m4a')) await _delete(file.path);
    }
  }

  Future<List<File>> _kept() async => [
    if (await cache.exists())
      await for (final file in cache.list())
        if (file is File && file.path.endsWith('.m4a')) file,
  ];

  @override
  Future<int> cacheSize() async {
    var size = 0;
    for (final file in await _kept()) {
      size += await file.length();
    }
    return size;
  }

  /// How many songs are here in parts.
  Future<int> count() async =>
      (await _kept()).where((file) => file.path.endsWith('-music.m4a')).length;

  @override
  Future<void> clearCache() async {
    for (final file in await _kept()) {
      await _delete(file.path);
    }
  }

  /// Deletes the songs played longest ago, both parts at once, past the
  /// [limit]; never the one at [keep].
  Future<void> trim({String? keep}) async {
    final max = await limit();
    final kept = keep == null ? null : await KaraokeFiles.keyOf(keep);
    final songs = <String, ({int size, DateTime played, List<File> files})>{};
    for (final file in await _kept()) {
      final name = p.basename(file.path);
      final key = name.substring(0, name.lastIndexOf('-'));
      final stat = await file.stat();
      final song = songs[key];
      songs[key] = (
        size: (song?.size ?? 0) + stat.size,
        played: song == null || stat.modified.isAfter(song.played)
            ? stat.modified
            : song.played,
        files: [...?song?.files, file],
      );
    }
    final order = songs.entries.toList()
      ..sort((a, b) {
        if (a.key == kept) return -1;
        if (b.key == kept) return 1;
        return b.value.played.compareTo(a.value.played);
      });
    var size = 0;
    for (final MapEntry(:key, value: song) in order) {
      size += song.size;
      if (size > max && key != kept) {
        for (final file in song.files) {
          await _delete(file.path);
        }
      }
    }
  }

  static Future<void> _delete(String path) async {
    try {
      await File(path).delete();
    } on FileSystemException {
      // Not there, or in use.
    }
  }
}

/// The laptop's side: takes the song at [path] apart for the phone, into
/// two files in [to]. Taken apart twice, as natural vocals does: nothing
/// of the singer should be left in the music. Completing [gone] stops it.
Future<({String music, String singer})> makeParts(
  KaraokeFiles files,
  String path,
  Directory to, {
  required String model,
  required void Function(double progress) progress,
  required Future<void> gone,
  AudioCodec codec = const AudioCodec(),
}) => files.forPhone(path, () async {
  var stopped = false;
  gone.then((_) {
    stopped = true;
    return files.cancelForPhone(path);
  }).ignore();
  void check() {
    if (stopped) throw StateError('The phone went');
  }

  await to.create(recursive: true);
  // Sent as the Wi-Fi broke, a file is still open and can't be deleted then.
  final old = DateTime.now().subtract(const Duration(hours: 1));
  await for (final file in to.list()) {
    if ((await file.stat()).modified.isBefore(old)) {
      await PhoneKaraoke._delete(file.path);
    }
  }
  final name = p.join(
    to.path,
    DateTime.now().microsecondsSinceEpoch.toString(),
  );
  final music = '$name-music.m4a';
  final singer = '$name-singer.m4a';
  final voice = '$name-singer.wav';
  var ok = false;
  try {
    final band = await files.cleanMusic(
      path,
      model: model,
      progress: (done) => progress(done * 0.9),
    );
    check();
    await vocalsOnly(await files.decoded(path), band, voice);
    check();
    await Future.wait([codec.toM4a(band, music), codec.toM4a(voice, singer)]);
    check();
    ok = true;
    progress(1);
    return (music: music, singer: singer);
  } finally {
    for (final file in [voice, if (!ok) music, if (!ok) singer]) {
      await PhoneKaraoke._delete(file);
    }
  }
});

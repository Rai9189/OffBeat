import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:path/path.dart' as p;

import '../models/song.dart';
import 'audio_permission.dart';
import 'tag_writer.dart';

/// How far a scan is: songs read so far, out of the songs found.
typedef ScanProgress = void Function(int done, int total);

/// Finds MP3 files inside the chosen music folders and reads their tags.
class LibraryScanner {
  const LibraryScanner();

  /// Scans [folders] in a background isolate so the UI does not freeze.
  ///
  /// On Android the files come from the system's media index instead of
  /// walking the storage. [known] songs (from the database) are kept when
  /// their file still exists, even before the index catches up (e.g. after
  /// OffBeat renamed them); with [reread] false their tags aren't read
  /// again, which makes the quiet rescans fast.
  ///
  /// Cover images are saved as files in [coverDir] so lists don't have to
  /// keep every image in memory.
  ///
  /// [onProgress] hears how many songs are read out of how many were found,
  /// a few times a second.
  Future<List<Song>> scan(
    List<String> folders, {
    String? coverDir,
    Map<String, Song> known = const {},
    bool reread = true,
    ScanProgress? onProgress,
  }) async {
    final indexed = await indexedMp3Files();
    final progress = ReceivePort();
    progress.listen((message) {
      final [done, total] = message as List<Object?>;
      onProgress?.call(done! as int, total! as int);
    });
    try {
      return await _inBackground(
        folders,
        coverDir,
        indexed,
        known,
        reread,
        progress.sendPort,
      );
    } finally {
      progress.close();
    }
  }

  /// The isolate's closure is made here, in a static method: one made in
  /// [scan] shared its variables with [scan]'s other closure, which holds
  /// the caller's onProgress, and that can't cross to an isolate: every
  /// scan failed ("object is unsendable").
  static Future<List<Song>> _inBackground(
    List<String> folders,
    String? coverDir,
    List<String>? indexed,
    Map<String, Song> known,
    bool reread,
    SendPort send,
  ) => Isolate.run(
    () => scanSync(
      folders,
      coverDir: coverDir,
      indexed: indexed,
      known: known,
      reread: reread,
      onProgress: (done, total) => send.send([done, total]),
    ),
  );

  /// Collects every music file (MP3, FLAC, M4A, ...) in [folders], sorted by title: from
  /// [indexed] when given, otherwise by walking the folders.
  ///
  /// Hidden folders (starting with `.`) and folders we are not allowed to
  /// read are skipped instead of stopping the whole scan.
  static List<Song> scanSync(
    List<String> folders, {
    String? coverDir,
    List<String>? indexed,
    Map<String, Song> known = const {},
    bool reread = true,
    ScanProgress? onProgress,
  }) {
    final paths = <String>{};
    if (indexed == null) {
      for (final folder in folders) {
        _collect(Directory(folder), paths);
      }
    } else {
      paths.addAll(indexed.where((path) => whyLeftOut(folders, path) == null));
    }
    paths.addAll(
      known.keys.where(
        (path) => _isVisibleIn(folders, path) && File(path).existsSync(),
      ),
    );
    if (indexed != null) {
      final spelled = oneSpellingPerFolder(paths);
      paths
        ..clear()
        ..addAll(spelled);
    }
    if (coverDir != null) Directory(coverDir).createSync(recursive: true);

    Song read(String path) {
      final old = known[path];
      // The saved cover can be gone when Android cleared the app's cache;
      // songs saved before sizes were read get their new details once.
      final usable =
          old != null &&
          old.size != null &&
          (old.coverPath == null || File(old.coverPath!).existsSync());
      return !reread && usable ? old : readSong(path, coverDir: coverDir);
    }

    // Told when the count is known, then about ten times a second: a call
    // per file would slow a big scan down.
    final total = paths.length;
    onProgress?.call(0, total);
    final clock = Stopwatch()..start();
    var done = 0;
    final songs = <Song>[];
    for (final path in paths) {
      songs.add(read(path));
      done++;
      if (clock.elapsedMilliseconds >= 100) {
        onProgress?.call(done, total);
        clock.reset();
      }
    }
    onProgress?.call(total, total);
    return songs
      ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
  }

  /// Why a scan leaves out [path], a file Android lists, or null when it
  /// reads it. Library check shows these reasons.
  static String? whyLeftOut(List<String> folders, String path) {
    if (!isAudioFile(path)) return 'Not a kind of file OffBeat plays';
    if (!folders.any((folder) => p.isWithin(folder, path))) {
      return 'Outside your music folders';
    }
    if (!_isVisibleIn(folders, path)) {
      return 'In a folder whose name starts with a dot, which stays hidden';
    }
    if (!File(path).existsSync()) {
      return "Android lists it, but OffBeat can't find the file";
    }
    return null;
  }

  /// Android lists some files under a folder name that differs only in
  /// case (Android/media and android/media): one folder on the phone, two
  /// to OffBeat, shown twice in Hidden and half missing in Library check.
  /// Each folder gets the spelling most of its files have.
  @visibleForTesting
  static Set<String> oneSpellingPerFolder(Iterable<String> paths) {
    final spellings = <String, Map<String, int>>{};
    for (final path in paths) {
      final folder = p.dirname(path);
      final counts = spellings.putIfAbsent(folder.toLowerCase(), () => {});
      counts[folder] = (counts[folder] ?? 0) + 1;
    }
    String spelling(String folder) {
      final counts = spellings[folder.toLowerCase()]!;
      if (counts.length == 1) return folder;
      // Most files win; a tie goes to the capitals, as Android names them.
      return counts.entries
          .reduce(
            (a, b) =>
                b.value > a.value ||
                    (b.value == a.value && b.key.compareTo(a.key) < 0)
                ? b
                : a,
          )
          .key;
    }

    return {
      for (final path in paths)
        // Only the folder changes: the name and its separator stay.
        spelling(p.dirname(path)) + path.substring(p.dirname(path).length),
    };
  }

  /// Whether [path] is inside one of [folders], not in a hidden folder.
  static bool _isVisibleIn(List<String> folders, String path) => folders.any(
    (folder) =>
        p.isWithin(folder, path) &&
        !p
            .split(p.relative(p.dirname(path), from: folder))
            .any((part) => part.startsWith('.') && part != '.'),
  );

  /// Reads the ID3 tags of one file. Missing tags fall back to the file
  /// name (title) and "Unknown artist".
  static Song readSong(String path, {String? coverDir}) {
    final fallback = Song.fromPath(path);
    try {
      final cached = coverDir == null ? null : _findCachedCover(coverDir, path);
      final tags = readMetadata(
        File(path),
        getImage: coverDir != null && cached == null,
      );
      // Our own ID3v2 reader keeps the artist and album artist apart; the
      // library's values cover ID3v1-only files.
      final id3 = readTags(path);
      // A broken ID3 tag: the other reader reads past the break, so only
      // the file name and what our reader got are trusted.
      final other = id3.damaged ? null : tags;
      return Song(
        path: path,
        title: id3.title ?? _clean(other?.title) ?? fallback.title,
        version: id3.version,
        artist: id3.artist ?? _clean(other?.artist) ?? Song.unknownArtist,
        featuring: id3.featuring,
        album: id3.album ?? _clean(other?.album),
        duration: tags.duration,
        coverPath: cached ?? _saveCover(coverDir, path, tags.pictures),
        year: id3.year ?? other?.year?.year,
        size: _sizeOf(path),
      );
    } catch (_) {
      // Broken or untagged file: still list it, playback decides later.
      return Song(path: path, title: fallback.title, size: _sizeOf(path));
    }
  }

  static int? _sizeOf(String path) {
    try {
      return File(path).lengthSync();
    } on FileSystemException {
      return null;
    }
  }

  /// Cover file name: a hash of the song path, so it is stable between scans.
  static String _coverBaseName(String songPath) =>
      md5.convert(utf8.encode(songPath)).toString();

  /// Deletes the saved cover of [songPath], so the next [readSong] reads
  /// the cover from the file again (after it was changed).
  static void forgetCover(String coverDir, String songPath) {
    final base = p.join(coverDir, _coverBaseName(songPath));
    for (final ext in const ['.jpg', '.png']) {
      final file = File('$base$ext');
      if (file.existsSync()) file.deleteSync();
    }
  }

  static String? _findCachedCover(String coverDir, String songPath) {
    final base = p.join(coverDir, _coverBaseName(songPath));
    for (final ext in const ['.jpg', '.png']) {
      if (File('$base$ext').existsSync()) return '$base$ext';
    }
    return null;
  }

  static String? _saveCover(
    String? coverDir,
    String songPath,
    List<Picture> pictures,
  ) {
    if (coverDir == null || pictures.isEmpty) return null;
    final picture = pictures.firstWhere(
      (pic) => pic.pictureType == PictureType.coverFront,
      orElse: () => pictures.first,
    );
    if (picture.bytes.isEmpty) return null;

    final ext = picture.mimetype.contains('png') ? '.png' : '.jpg';
    final file = File(p.join(coverDir, '${_coverBaseName(songPath)}$ext'));
    file.writeAsBytesSync(picture.bytes, flush: true);
    return file.path;
  }

  static String? _clean(String? value) {
    final trimmed = value?.replaceAll('\u0000', '').trim();
    return trimmed == null || trimmed.isEmpty ? null : fixSwappedUtf16(trimmed);
  }

  /// audio_metadata_reader 1.8.1 decodes every UTF-16 tag as little-endian,
  /// so big-endian tags come out byte-swapped: "Hello" turns into
  /// "￾䠀攀氀氀漀". A leading U+FFFE (a misread big-endian BOM) proves the
  /// swap; without it (big-endian tags with no BOM) we only swap back when
  /// that gives plain Latin text, so real CJK titles stay as they are.
  static String fixSwappedUtf16(String text) {
    final hasSwappedBom = text.startsWith('￾');
    final units = hasSwappedBom ? text.substring(1).codeUnits : text.codeUnits;
    final swapped = [
      for (final unit in units) ((unit & 0xFF) << 8) | (unit >> 8),
    ];
    final isLatin = swapped.every((unit) => unit >= 0x20 && unit < 0x250);
    return hasSwappedBom || isLatin ? String.fromCharCodes(swapped) : text;
  }

  static void _collect(Directory dir, Set<String> paths) {
    final List<FileSystemEntity> entries;
    try {
      entries = dir.listSync(followLinks: false);
    } on FileSystemException {
      return;
    }

    for (final entry in entries) {
      final name = p.basename(entry.path);
      if (entry is Directory) {
        if (!name.startsWith('.')) _collect(entry, paths);
      } else if (entry is File && isAudioFile(name)) {
        paths.add(entry.path);
      }
    }
  }
}

/// Folders to scan by default: the internal storage and any SD card on
/// Android, the user's Music folder on Windows.
List<String> defaultMusicFolders() {
  final candidates = <String>[];
  if (Platform.isAndroid) {
    candidates.add('/storage/emulated/0');
    // SD cards and USB drives are mounted as /storage/XXXX-XXXX.
    try {
      for (final entry in Directory('/storage').listSync()) {
        final name = p.basename(entry.path);
        if (entry is Directory && name != 'emulated' && name != 'self') {
          candidates.add(entry.path);
        }
      }
    } on FileSystemException {
      // No access to /storage: internal storage only.
    }
  } else if (Platform.isWindows) {
    final home = Platform.environment['USERPROFILE'];
    if (home != null) candidates.add(p.join(home, 'Music'));
  }
  return candidates.where((path) => Directory(path).existsSync()).toList();
}

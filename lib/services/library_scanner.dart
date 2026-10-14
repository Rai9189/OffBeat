import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import '../models/song.dart';

/// Finds MP3 files inside the chosen music folders and reads their tags.
class LibraryScanner {
  const LibraryScanner();

  /// Scans [folders] in a background isolate so the UI does not freeze.
  ///
  /// Cover images are saved as files in [coverDir] so lists don't have to
  /// keep every image in memory.
  Future<List<Song>> scan(List<String> folders, {String? coverDir}) {
    return Isolate.run(() => scanSync(folders, coverDir: coverDir));
  }

  /// Recursively collects every `.mp3` file in [folders], sorted by title.
  ///
  /// Hidden folders (starting with `.`) and folders we are not allowed to
  /// read are skipped instead of stopping the whole scan.
  static List<Song> scanSync(List<String> folders, {String? coverDir}) {
    final paths = <String>{};
    for (final folder in folders) {
      _collect(Directory(folder), paths);
    }
    if (coverDir != null) Directory(coverDir).createSync(recursive: true);

    final songs =
        paths.map((path) => readSong(path, coverDir: coverDir)).toList()..sort(
          (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
        );
    return songs;
  }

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
      return Song(
        path: path,
        title: _clean(tags.title) ?? fallback.title,
        artist: _clean(tags.artist) ?? Song.unknownArtist,
        album: _clean(tags.album),
        duration: tags.duration,
        coverPath: cached ?? _saveCover(coverDir, path, tags.pictures),
      );
    } catch (_) {
      // Broken or untagged file: still list it, playback decides later.
      return fallback;
    }
  }

  /// Cover file name: a hash of the song path, so it is stable between scans.
  static String _coverBaseName(String songPath) =>
      md5.convert(utf8.encode(songPath)).toString();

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
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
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
      } else if (entry is File && name.toLowerCase().endsWith('.mp3')) {
        paths.add(entry.path);
      }
    }
  }
}

/// Common music folders that exist on this device.
List<String> defaultMusicFolders() {
  final candidates = <String>[];
  if (Platform.isAndroid) {
    candidates.addAll([
      '/storage/emulated/0/Music',
      '/storage/emulated/0/Download',
    ]);
  } else if (Platform.isWindows) {
    final home = Platform.environment['USERPROFILE'];
    if (home != null) candidates.add(p.join(home, 'Music'));
  }
  return candidates.where((path) => Directory(path).existsSync()).toList();
}

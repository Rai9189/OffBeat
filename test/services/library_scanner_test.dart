import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/services/library_scanner.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory root;

  setUp(() {
    root = Directory.systemTemp.createTempSync('offbeat_scan_');
  });

  tearDown(() {
    root.deleteSync(recursive: true);
  });

  void touch(String relativePath) {
    File(p.join(root.path, relativePath)).createSync(recursive: true);
  }

  test('finds mp3 files in subfolders, sorted by title', () {
    touch('b song.mp3');
    touch('Album/A Song.mp3');
    touch('Album/Disc 2/c song.MP3');

    final songs = LibraryScanner.scanSync([root.path]);

    expect(songs.map((s) => s.title), ['A Song', 'b song', 'c song']);
  });

  test('ignores other file types and hidden folders', () {
    touch('song.mp3');
    touch('cover.jpg');
    touch('lyrics.lrc');
    touch('.thumbnails/hidden.mp3');

    final songs = LibraryScanner.scanSync([root.path]);

    expect(songs.map((s) => s.title), ['song']);
  });

  test('does not list the same file twice for overlapping folders', () {
    touch('Album/song.mp3');

    final songs = LibraryScanner.scanSync([
      root.path,
      p.join(root.path, 'Album'),
    ]);

    expect(songs, hasLength(1));
  });

  test('skips folders that do not exist', () {
    touch('song.mp3');

    final songs = LibraryScanner.scanSync([
      p.join(root.path, 'missing'),
      root.path,
    ]);

    expect(songs, hasLength(1));
  });

  test('uses the parent folder name as folderName', () {
    touch('Download/song.mp3');

    final songs = LibraryScanner.scanSync([root.path]);

    expect(songs.single.folderName, 'Download');
  });
}

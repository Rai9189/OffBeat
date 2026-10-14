import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/models/song.dart';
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

  /// Writes a minimal ID3v2.3 tag (no audio) with the given text frames.
  String writeTagged(
    String relativePath,
    Map<String, String> frames, {
    List<int>? jpegCover,
  }) {
    final body = BytesBuilder();
    final allFrames = <String, List<int>>{
      for (final e in frames.entries)
        e.key: [0, ...latin1.encode(e.value)], // 0 = ISO-8859-1
      if (jpegCover != null)
        // encoding, mime + \0, type 3 (front cover), empty description \0
        'APIC': [0, ...ascii.encode('image/jpeg'), 0, 3, 0, ...jpegCover],
    };
    allFrames.forEach((id, data) {
      body
        ..add(ascii.encode(id))
        ..add([
          (data.length >> 24) & 0xff,
          (data.length >> 16) & 0xff,
          (data.length >> 8) & 0xff,
          data.length & 0xff,
        ])
        ..add([0, 0])
        ..add(data);
    });
    final size = body.length;
    final file = File(p.join(root.path, relativePath))
      ..createSync(recursive: true)
      ..writeAsBytesSync([
        ...ascii.encode('ID3'),
        3,
        0,
        0,
        (size >> 21) & 0x7f,
        (size >> 14) & 0x7f,
        (size >> 7) & 0x7f,
        size & 0x7f,
        ...body.takeBytes(),
      ]);
    return file.path;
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

  test('reads title, artist and album from ID3 tags', () {
    final path = writeTagged('tagged.mp3', {
      'TIT2': 'Real Title',
      'TPE1': 'Some Artist',
      'TALB': 'Some Album',
    });

    final song = LibraryScanner.readSong(path);

    expect(song.title, 'Real Title');
    expect(song.artist, 'Some Artist');
    expect(song.album, 'Some Album');
  });

  test('falls back to file name and unknown artist without tags', () {
    touch('No Tags Here.mp3');

    final song = LibraryScanner.readSong(p.join(root.path, 'No Tags Here.mp3'));

    expect(song.title, 'No Tags Here');
    expect(song.artist, Song.unknownArtist);
    expect(song.album, isNull);
  });

  test('saves the embedded cover into the cover folder', () {
    final coverDir = p.join(root.path, 'covers');
    final path = writeTagged(
      'with_cover.mp3',
      {'TIT2': 'Cover Song'},
      jpegCover: [0xFF, 0xD8, 0xFF, 1, 2, 3],
    );

    final song = LibraryScanner.scanSync([
      root.path,
    ], coverDir: coverDir).single;

    expect(song.path, path);
    expect(song.coverPath, isNotNull);
    expect(p.isWithin(coverDir, song.coverPath!), isTrue);
    expect(File(song.coverPath!).readAsBytesSync(), [
      0xFF,
      0xD8,
      0xFF,
      1,
      2,
      3,
    ]);

    // A second scan reuses the cached file.
    final again = LibraryScanner.readSong(path, coverDir: coverDir);
    expect(again.coverPath, song.coverPath);
  });

  test('has no cover when the file has none', () {
    final coverDir = p.join(root.path, 'covers');
    writeTagged('no_cover.mp3', {'TIT2': 'Plain'});

    final song = LibraryScanner.scanSync([
      root.path,
    ], coverDir: coverDir).single;

    expect(song.coverPath, isNull);
  });
}

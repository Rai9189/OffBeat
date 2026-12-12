import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/models/song.dart';
import 'package:offbeat/services/library_scanner.dart';
import 'package:offbeat/services/tag_writer.dart';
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
    Map<String, List<int>> rawFrames = const {},
  }) {
    final body = BytesBuilder();
    final allFrames = <String, List<int>>{
      for (final e in frames.entries)
        e.key: [0, ...latin1.encode(e.value)], // 0 = ISO-8859-1
      ...rawFrames,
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

  test('tells how far it is: from none read to all of them', () {
    touch('a.mp3');
    touch('b.mp3');
    touch('c.mp3');
    final heard = <(int, int)>[];

    LibraryScanner.scanSync([
      root.path,
    ], onProgress: (done, total) => heard.add((done, total)));

    expect(heard.first, (0, 3));
    expect(heard.last, (3, 3));
  });

  // The progress crosses from the background isolate; what arrives after
  // the songs is not waited for, so only the scan itself is checked here.
  test('the scan in the background works with progress on', () async {
    touch('a.mp3');
    touch('b.mp3');
    final heard = <(int, int)>[];

    final songs = await const LibraryScanner().scan([
      root.path,
    ], onProgress: (done, total) => heard.add((done, total)));

    expect(songs, hasLength(2));
    expect(heard.every((p) => p.$1 <= p.$2 && p.$2 == 2), isTrue);
  });

  // The library's onProgress holds the notifier, which can't cross to an
  // isolate; once it went along with the scan and every scan failed.
  test('the scan works when onProgress holds what can\'t cross', () async {
    touch('a.mp3');
    final port = ReceivePort();
    addTearDown(port.close);

    final songs = await const LibraryScanner().scan([
      root.path,
    ], onProgress: (done, total) => port.hashCode);

    expect(songs, hasLength(1));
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

  test('reads title, version, artist and album from ID3 tags', () {
    final path = writeTagged('tagged.mp3', {
      'TIT2': 'Real Title',
      'TIT3': 'Remix',
      'TPE1': 'Some Artist',
      'TALB': 'Some Album',
    });

    final song = LibraryScanner.readSong(path);

    expect(song.title, 'Real Title');
    expect(song.version, 'Remix');
    expect(song.artist, 'Some Artist');
    expect(song.album, 'Some Album');
  });

  test('reads UTF-16 big-endian tags without turning them into CJK', () {
    // Encoding 1 = UTF-16 with BOM; FE FF = big-endian.
    List<int> utf16Be(String s) => [
      1,
      0xFE,
      0xFF,
      for (final unit in s.codeUnits) ...[unit >> 8, unit & 0xFF],
    ];
    // FF FE = little-endian, which the package already reads correctly.
    List<int> utf16Le(String s) => [
      1,
      0xFF,
      0xFE,
      for (final unit in s.codeUnits) ...[unit & 0xFF, unit >> 8],
    ];
    final path = writeTagged(
      'utf16.mp3',
      const {},
      rawFrames: {'TIT2': utf16Be('Café Song'), 'TPE1': utf16Le('周杰伦')},
    );

    final song = LibraryScanner.readSong(path);

    expect(song.title, 'Café Song');
    expect(song.artist, '周杰伦');
  });

  test('a broken ID3 tag gives the file name, not text read past it', () {
    // TIT2 claims far more bytes than the tag holds; the next bytes are
    // another frame, which a looser reader glues on: "helloTXXX".
    final title = [...ascii.encode('TIT2'), 0, 0x7F, 0x7F, 0x7F, 0, 0];
    final text = [3, ...ascii.encode('hello')];
    final next = [
      ...ascii.encode('TXXX'),
      0,
      0,
      0,
      5,
      0,
      0,
      3,
      ...'a b'.codeUnits,
      0,
    ];
    final tag = [
      ...ascii.encode('ID3'),
      4,
      0,
      0,
      0,
      0,
      0,
      title.length + text.length,
    ];
    final path = p.join(root.path, 'Broken Song.mp3');
    File(path).writeAsBytesSync([
      ...tag,
      ...title,
      ...text,
      ...next,
      ...List.filled(4000, 0),
    ]);

    expect(readTags(path).damaged, isTrue);
    expect(LibraryScanner.readSong(path).title, 'Broken Song');
  });

  test('fixSwappedUtf16 leaves normal text alone', () {
    expect(LibraryScanner.fixSwappedUtf16('Hello World'), 'Hello World');
    expect(LibraryScanner.fixSwappedUtf16('周杰伦'), '周杰伦');
    expect(LibraryScanner.fixSwappedUtf16('Beyoncé'), 'Beyoncé');
    expect(LibraryScanner.fixSwappedUtf16('䠀攀氀氀漀'), 'Hello');
    // Big-endian CJK with its misread BOM.
    final swappedCjk = String.fromCharCodes([
      0xFFFE,
      for (final unit in '周杰伦'.codeUnits) ((unit & 0xFF) << 8) | (unit >> 8),
    ]);
    expect(LibraryScanner.fixSwappedUtf16(swappedCjk), '周杰伦');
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

  test('uses the media index instead of walking the folders', () {
    touch('Music/indexed.mp3');
    touch('Music/.hidden/secret.mp3');
    touch('Music/not indexed yet.mp3');
    touch('Other/elsewhere.mp3');
    final music = p.join(root.path, 'Music');

    final songs = LibraryScanner.scanSync(
      [music],
      indexed: [
        p.join(music, 'indexed.mp3'),
        p.join(music, '.hidden', 'secret.mp3'),
        p.join(music, 'deleted.mp3'), // still in the index, file is gone
        p.join(root.path, 'Other', 'elsewhere.mp3'), // outside the folder
      ],
    );

    expect([for (final song in songs) song.title], ['indexed']);
  });

  test('a folder Android lists in two spellings becomes one', () {
    const audio = '/storage/emulated/0/Android/media/WhatsApp Audio';
    const lower = '/storage/emulated/0/android/media/WhatsApp Audio';
    expect(
      LibraryScanner.oneSpellingPerFolder([
        '$audio/a.opus',
        '$audio/b.opus',
        '$lower/c.opus',
        '$lower/a.opus', // the same file, listed twice
        '/storage/emulated/0/Music/song.mp3',
      ]),
      {
        '$audio/a.opus',
        '$audio/b.opus',
        '$audio/c.opus',
        '/storage/emulated/0/Music/song.mp3',
      },
    );
    // A tie goes to the capitals.
    expect(
      LibraryScanner.oneSpellingPerFolder(['$lower/x.mp3', '$audio/y.mp3']),
      {'$audio/x.mp3', '$audio/y.mp3'},
    );
  });

  test('keeps known songs the index has not caught up with', () {
    touch('Music/renamed.mp3');
    final music = p.join(root.path, 'Music');
    final path = p.join(music, 'renamed.mp3');
    final known = Song(
      path: path,
      title: 'From the database',
      artist: 'A',
      size: 0,
    );

    final reread = LibraryScanner.scanSync(
      [music],
      indexed: [],
      known: {path: known},
    );
    final quiet = LibraryScanner.scanSync(
      [music],
      indexed: [],
      known: {path: known},
      reread: false,
    );

    // Reading again gives the file's own title; a quiet scan keeps it.
    expect(reread.single.title, 'renamed');
    expect(quiet.single.title, 'From the database');

    // Songs saved before sizes were read are read once more.
    final noSize = LibraryScanner.scanSync(
      [music],
      indexed: [],
      known: {path: Song(path: path, title: 'From the database', artist: 'A')},
      reread: false,
    );
    expect(noSize.single.title, 'renamed');
    expect(noSize.single.size, 0);
  });
}

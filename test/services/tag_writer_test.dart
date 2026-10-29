import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/services/tag_writer.dart';
import 'package:path/path.dart' as p;

/// A tiny MP3 with no tags: ten silent MPEG-1 Layer III frames
/// (128 kbps, 44.1 kHz, 417 bytes each).
/// An ID3v2.3 tag with [frames] (id → content), as other apps write it.
Uint8List id3v23(Map<String, List<int>> frames) {
  final body = <int>[
    for (final MapEntry(key: id, value: content) in frames.entries) ...[
      ...id.codeUnits,
      ...[0, 0, content.length >> 8, content.length & 0xFF],
      0,
      0,
      ...content,
    ],
  ];
  final size = body.length;
  return Uint8List.fromList([
    ...'ID3'.codeUnits,
    3,
    0,
    0,
    (size >> 21) & 0x7F,
    (size >> 14) & 0x7F,
    (size >> 7) & 0x7F,
    size & 0x7F,
    ...body,
  ]);
}

/// UTF-16 big-endian text with a BOM, encoding 1.
List<int> utf16be(String text) => [
  0xFE,
  0xFF,
  for (final unit in text.codeUnits) ...[unit >> 8, unit & 0xFF],
];

Uint8List silentMp3() {
  final frame = Uint8List(417)..setAll(0, [0xFF, 0xFB, 0x90, 0x64]);
  return Uint8List.fromList([for (var i = 0; i < 10; i++) ...frame]);
}

void main() {
  late Directory dir;
  late String path;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('offbeat_tags_');
    path = p.join(dir.path, 'song.mp3');
    File(path).writeAsBytesSync(silentMp3());
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('writes tags into a file that had none and reads them back', () {
    writeTags(
      path,
      const SongTags(
        title: 'Lagu Baru',
        version: 'Sped up',
        artist: 'Artis',
        album: 'Album',
        albumArtist: 'Various',
        genre: 'Pop',
        year: 2024,
        track: 3,
        disc: 1,
        lyrics: '[00:01.00]Halo',
      ),
    );

    final tags = readTags(path);
    expect(tags.title, 'Lagu Baru');
    expect(tags.version, 'Sped up');
    expect(tags.artist, 'Artis');
    expect(tags.album, 'Album');
    expect(tags.albumArtist, 'Various');
    expect(tags.genre, 'Pop');
    expect(tags.year, 2024);
    expect(tags.track, 3);
    expect(tags.disc, 1);
    expect(tags.lyrics, '[00:01.00]Halo');
    // The audio frames are kept after the new tag.
    expect(File(path).lengthSync(), greaterThan(4170));
  });

  test('changes and removes the cover; other edits keep it', () {
    final png = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 1, 2, 3]);
    writeTags(
      path,
      const SongTags(title: 'A'),
      cover: CoverChange.image(png, 'image/png'),
    );
    writeTags(path, const SongTags(title: 'B'));

    var cover = readCover(path);
    expect(cover, png);

    writeTags(
      path,
      const SongTags(title: 'B'),
      cover: const CoverChange.remove(),
    );
    cover = readCover(path);
    expect(cover, isNull);
    expect(readTags(path).title, 'B');
  });

  test('clearing a field removes it from the file', () {
    writeTags(path, const SongTags(title: 'A', album: 'Old'));
    writeTags(path, const SongTags(title: 'A'));
    expect(readTags(path).album, isNull);
  });

  test('keeps frames it does not edit and reads big-endian UTF-16', () {
    File(path).writeAsBytesSync([
      ...id3v23({
        'TIT2': [1, ...utf16be('Judul Lama')],
        'TCOM': [0, ...'Composer'.codeUnits],
        'USLT': [0, ...'eng'.codeUnits, 0, ...'Lirik lama'.codeUnits],
      }),
      ...silentMp3(),
    ]);
    expect(readTags(path).title, 'Judul Lama');
    expect(readTags(path).lyrics, 'Lirik lama');

    writeTags(path, const SongTags(title: 'Judul Baru', lyrics: 'Lirik lama'));

    final bytes = File(path).readAsBytesSync();
    expect(String.fromCharCodes(bytes), contains('TCOM'));
    expect(readTags(path).title, 'Judul Baru');
    expect(readTags(path).lyrics, 'Lirik lama');
    // The audio after the tag is unchanged.
    expect(bytes.sublist(bytes.length - 4170), silentMp3());
  });
}

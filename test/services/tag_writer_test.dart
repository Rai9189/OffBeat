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

  test('spots M4A saved as .mp3, with or without an ID3 tag in front', () {
    final m4a = [0, 0, 0, 0x18, ...'ftypdash'.codeUnits];
    File(path).writeAsBytesSync(m4a);
    expect(isM4aNamedMp3(path), isTrue);
    File(path).writeAsBytesSync([...id3v23({}), ...m4a]);
    expect(isM4aNamedMp3(path), isTrue);
    File(path).writeAsBytesSync(silentMp3());
    expect(isM4aNamedMp3(path), isFalse);
  });

  test('refuses an M4A saved as .mp3 and leaves it untouched', () {
    final m4a = Uint8List.fromList([0, 0, 0, 0x18, ...'ftypdash'.codeUnits]);
    File(path).writeAsBytesSync(m4a);
    expect(
      () => writeTags(path, const SongTags(title: 'X')),
      throwsUnsupportedError,
    );
    expect(File(path).readAsBytesSync(), m4a);
  });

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

  test('featuring is kept in its own TXXX frame; other TXXX frames stay', () {
    File(path).writeAsBytesSync([
      ...id3v23({
        'TXXX': [0, ...'MOOD'.codeUnits, 0, ...'Happy'.codeUnits],
      }),
      ...silentMp3(),
    ]);

    writeTags(
      path,
      const SongTags(title: 'On The Floor', featuring: 'Pitbull'),
    );
    expect(readTags(path).featuring, 'Pitbull');
    writeTags(path, const SongTags(title: 'On The Floor', featuring: 'Ne-Yo'));
    expect(readTags(path).featuring, 'Ne-Yo');
    expect(
      String.fromCharCodes(File(path).readAsBytesSync()),
      contains('MOOD'),
    );

    writeTags(path, const SongTags(title: 'On The Floor'));
    expect(readTags(path).featuring, isNull);
    expect(
      String.fromCharCodes(File(path).readAsBytesSync()),
      contains('MOOD'),
    );
  });

  test('M4A free-form items: version and featuring set, replaced, removed', () {
    List<int> box(String type, List<int> body) {
      final size = 8 + body.length;
      return [
        size >> 24 & 0xFF,
        size >> 16 & 0xFF,
        size >> 8 & 0xFF,
        size & 0xFF,
        ...type.codeUnits,
        ...body,
      ];
    }

    const audio = [9, 8, 7, 6, 5];
    List<int> moov(int offset) => box('moov', [
      ...box(
        'trak',
        box(
          'mdia',
          box(
            'minf',
            box(
              'stbl',
              box('stco', [
                0, 0, 0, 0, 0, 0, 0, 1, //
                offset >> 24 & 0xFF, offset >> 16 & 0xFF, offset >> 8 & 0xFF,
                offset & 0xFF,
              ]),
            ),
          ),
        ),
      ),
    ]);
    final ftyp = box('ftyp', 'M4A '.codeUnits);
    final head = ftyp.length + moov(0).length;
    final plain = prepareMp4(
      Uint8List.fromList([...ftyp, ...moov(head + 8), ...box('mdat', audio)]),
    )!;
    List<int> audioOf(Uint8List bytes) {
      final at = String.fromCharCodes(bytes).indexOf('stco');
      final offset = ByteData.sublistView(bytes).getUint32(at + 12);
      return bytes.sublist(offset, offset + audio.length);
    }

    Map<String, String> read(Uint8List bytes) {
      final m4a = p.join(dir.path, 'song.m4a');
      File(m4a).writeAsBytesSync(bytes);
      return readMp4Freeform(m4a);
    }

    var bytes = setMp4Freeform(plain, {
      'SUBTITLE': 'Live',
      'FEATURING': 'Pitbull',
    });
    expect(read(bytes), {'SUBTITLE': 'Live', 'FEATURING': 'Pitbull'});
    expect(audioOf(bytes), audio);

    bytes = setMp4Freeform(bytes, {'SUBTITLE': 'Acoustic', 'FEATURING': null});
    expect(read(bytes), {'SUBTITLE': 'Acoustic'});
    expect(audioOf(bytes), audio);

    bytes = setMp4Freeform(bytes, {'SUBTITLE': '', 'FEATURING': null});
    expect(read(bytes), isEmpty);
    expect(audioOf(bytes), audio);
  });

  test('readies an Android-made M4A: tag list added, audio still found', () {
    List<int> box(String type, List<int> body) {
      final size = 8 + body.length;
      return [
        size >> 24 & 0xFF,
        size >> 16 & 0xFF,
        size >> 8 & 0xFF,
        size & 0xFF,
        ...type.codeUnits,
        ...body,
      ];
    }

    const audio = [1, 2, 3, 4];
    List<int> stco(int offset) => box('stco', [
      0, 0, 0, 0, 0, 0, 0, 1, //
      offset >> 24 & 0xFF, offset >> 16 & 0xFF, offset >> 8 & 0xFF,
      offset & 0xFF,
    ]);
    List<int> moov(int offset) => box('moov', [
      ...box('trak', box('mdia', box('minf', box('stbl', stco(offset))))),
    ]);
    final ftyp = box('ftyp', 'M4A '.codeUnits);
    // The audio box with a 64-bit size, as Android's MediaMuxer writes it.
    final head = ftyp.length + moov(0).length;
    final file = Uint8List.fromList([
      ...ftyp,
      ...moov(head + 16),
      0,
      0,
      0,
      1,
      ...'mdat'.codeUnits,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      16 + audio.length,
      ...audio,
    ]);

    final ready = prepareMp4(file)!;
    final data = ByteData.sublistView(ready);
    // The chunk offset still points at the audio.
    final stcoAt = String.fromCharCodes(ready).indexOf('stco');
    final offset = data.getUint32(stcoAt + 12);
    expect(ready.sublist(offset, offset + audio.length), audio);
    // An empty tag list is there for the writer to fill.
    expect(String.fromCharCodes(ready).contains('ilst'), isTrue);
    // Nothing left to do the second time.
    expect(prepareMp4(ready), isNull);

    // Android's own QuickTime-style meta in moov is dropped, so tags don't
    // end up written twice; the audio is still found.
    final hdlr = box('hdlr', [
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      ...'mdta'.codeUnits,
      ...List.filled(12, 0),
    ]);
    final android = box('meta', [...hdlr, ...box('ilst', const [])]);
    final withAndroid = Uint8List.fromList([
      ...ftyp,
      ...box('moov', [
        ...android,
        ...box(
          'trak',
          box(
            'mdia',
            box('minf', box('stbl', stco(head + android.length + 16))),
          ),
        ),
      ]),
      0,
      0,
      0,
      1,
      ...'mdat'.codeUnits,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      16 + audio.length,
      ...audio,
    ]);
    final cleaned = prepareMp4(withAndroid)!;
    final text = String.fromCharCodes(cleaned);
    expect(text.contains('mdta'), isFalse);
    final at = ByteData.sublistView(cleaned)
        .getUint32(text.indexOf('stco') + 12);
    expect(cleaned.sublist(at, at + audio.length), audio);

    // A remuxed DASH download: audio first, then moov ending with an empty
    // udta right before Android's meta. The tag list goes in where the
    // dropped meta started (this used to throw a RangeError).
    final tail = Uint8List.fromList([
      ...ftyp,
      ...box('mdat', audio),
      ...box('moov', [
        ...box(
          'trak',
          box('mdia', box('minf', box('stbl', stco(ftyp.length + 8)))),
        ),
        ...box('udta', const []),
        ...android,
      ]),
    ]);
    final fixed = prepareMp4(tail)!;
    final fixedText = String.fromCharCodes(fixed);
    expect(fixedText.contains('mdta'), isFalse);
    expect(fixedText.contains('ilst'), isTrue);
    final audioAt = ftyp.length + 8;
    expect(fixed.sublist(audioAt, audioAt + audio.length), audio);
    expect(prepareMp4(fixed), isNull);
  });
}

import 'dart:io';
import 'dart:typed_data';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/services/tag_writer.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory dir;

  setUp(() => dir = Directory.systemTemp.createTempSync('offbeat_wav'));
  tearDown(() => dir.deleteSync(recursive: true));

  List<int> chunk(String id, List<int> content) => [
    ...id.codeUnits,
    ...(ByteData(
      4,
    )..setUint32(0, content.length, Endian.little)).buffer.asUint8List(),
    ...content,
    if (content.length.isOdd) 0,
  ];

  // 16-bit mono PCM at 8 kHz, an odd number of audio bytes, and an INFO
  // comment that should survive.
  final fmt =
      (ByteData(16)
            ..setUint16(0, 1, Endian.little)
            ..setUint16(2, 1, Endian.little)
            ..setUint32(4, 8000, Endian.little)
            ..setUint32(8, 16000, Endian.little)
            ..setUint16(12, 2, Endian.little)
            ..setUint16(14, 16, Endian.little))
          .buffer
          .asUint8List();
  final audio = List.generate(16001, (i) => i * 7 % 256);

  String wav() {
    final body = [
      ...'WAVE'.codeUnits,
      ...chunk('fmt ', fmt),
      ...chunk('data', audio),
      ...chunk('LIST', [
        ...'INFO'.codeUnits,
        ...chunk('ICMT', [...'kept'.codeUnits, 0]),
        ...chunk('INAM', [...'Old'.codeUnits, 0]),
      ]),
    ];
    final path = p.join(dir.path, 'song.wav');
    File(path).writeAsBytesSync([
      ...'RIFF'.codeUnits,
      ...(ByteData(
        4,
      )..setUint32(0, body.length, Endian.little)).buffer.asUint8List(),
      ...body,
    ]);
    return path;
  }

  /// The bytes of the "data" chunk, found by walking the chunks.
  List<int> dataOf(String path) {
    final bytes = File(path).readAsBytesSync();
    var pos = 12;
    while (pos + 8 <= bytes.length) {
      final size = ByteData.sublistView(bytes)
          .getUint32(pos + 4, Endian.little);
      if (String.fromCharCodes(bytes, pos, pos + 4) == 'data') {
        return bytes.sublist(pos + 8, pos + 8 + size);
      }
      pos += 8 + size + size % 2;
    }
    throw StateError('no data chunk');
  }

  final cover = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3]);

  test('WAV tags are written, read back, and the audio stays', () {
    final path = wav();
    expect(canWriteTags(path), isTrue);

    writeTags(
      path,
      const SongTags(
        title: 'Rewrite',
        artist: 'Ann',
        album: 'Story',
        year: 2024,
        track: 3,
        lyrics: '[00:01.00]Hello',
      ),
      cover: CoverChange.image(cover, 'image/jpeg'),
    );
    // Twice: still one tag of each kind, nothing doubled.
    writeTags(path, readTags(path));

    final tags = readTags(path);
    expect(
      (tags.title, tags.artist, tags.album, tags.year, tags.track),
      ('Rewrite', 'Ann', 'Story', 2024, 3),
    );
    expect(tags.lyrics, '[00:01.00]Hello');
    expect(readCover(path), cover);
    expect(dataOf(path), audio);

    // Other apps: the general reader sees the title too, and the INFO
    // comment nobody edited is still there.
    expect(readMetadata(File(path)).title, 'Rewrite');
    final text = String.fromCharCodes(File(path).readAsBytesSync());
    expect(text.contains('kept'), isTrue);
    expect('id3 '.allMatches(text).length, 1);
    expect('INFO'.allMatches(text).length, 1);
    expect(text.contains('Old'), isFalse);
  });

  test('a .wav that is something else is refused', () {
    final path = p.join(dir.path, 'backup.wav');
    File(path).writeAsBytesSync([...'PK'.codeUnits, 3, 4, 0, 0, 0, 0]);
    expect(
      () => writeTags(path, const SongTags(title: 'x')),
      throwsUnsupportedError,
    );
  });
}

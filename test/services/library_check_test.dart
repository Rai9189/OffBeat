import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/services/library_check.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory dir;

  setUp(() => dir = Directory.systemTemp.createTempSync('offbeat_check'));
  tearDown(() => dir.deleteSync(recursive: true));

  String file(String name, List<int> bytes) {
    final path = p.join(dir.path, name);
    File(path).writeAsBytesSync(bytes);
    return path;
  }

  final mp3Frame = [0xFF, 0xFB, 0x90, 0x64, ...List.filled(64, 0)];
  final m4a = [0, 0, 0, 0x20, ...'ftypM4A '.codeUnits, ...List.filled(20, 0)];
  // An ID3 tag of 4 bytes in front of the audio.
  List<int> id3(List<int> audio) => [
    ...'ID3'.codeUnits,
    4,
    0,
    0,
    0,
    0,
    0,
    4,
    1,
    2,
    3,
    4,
    ...audio,
  ];

  test('files that hold what their name says pass', () async {
    final paths = [
      file('a.mp3', mp3Frame),
      file('b.mp3', id3(mp3Frame)),
      file('c.m4a', m4a),
      file('d.flac', [...'fLaC'.codeUnits, 0, 0, 0, 0]),
      file('e.wav', [...'RIFF'.codeUnits, 0, 0, 0, 0, ...'WAVE'.codeUnits]),
      file('f.opus', [...'OggS'.codeUnits, 0, 0, 0, 0]),
      // A few zero bytes before the first MP3 frame.
      file('g.mp3', [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, ...mp3Frame]),
    ];
    expect(await checkFiles(paths), isEmpty);
  });

  test('finds M4A in .mp3, ZIP in .wav and empty files', () async {
    final fake = file('fake.mp3', id3(m4a));
    final zip = file('backup.wav', [...'PK'.codeUnits, 3, 4, 0, 0, 0, 0]);
    final empty = file('empty.mp3', []);
    final missing = p.join(dir.path, 'gone.mp3');

    expect(await checkFiles([fake, zip, empty, missing]), [
      (path: fake, problem: FileProblem.wrongType, holds: 'M4A'),
      (path: zip, problem: FileProblem.wrongType, holds: 'ZIP'),
      (path: empty, problem: FileProblem.unreadable, holds: null),
      (path: missing, problem: FileProblem.unreadable, holds: null),
    ]);
  });
}

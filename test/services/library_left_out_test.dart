import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/services/library_check.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory root;
  setUp(() => root = Directory.systemTemp.createTempSync('left_out_'));
  tearDown(() => root.deleteSync(recursive: true));

  String file(String path) {
    final f = File(p.normalize(p.join(root.path, path)))
      ..createSync(recursive: true);
    return f.path;
  }

  test('says why each music file in the folders is not in the library', () {
    final music = p.join(root.path, 'Music');
    final inLibrary = file('Music/A/Kakusei.mp3');
    final missed = file('Music/A/Kaijuu.mp3');
    final unlisted = file('Music/A/New.mp3');
    final dotted = file('Music/.hidden/Secret.mp3');
    final gone = p.normalize(p.join(music, 'A', 'Gone.mp3'));
    final outside = file('Other/Voice.mp3');
    file('Music/A/cover.jpg');

    final result = {
      for (final f in findLeftOut(
        [music],
        [inLibrary, missed, dotted, gone, outside],
        {inLibrary},
      ))
        p.basename(f.path): f.why,
    };

    expect(
      result.keys,
      unorderedEquals(['Kaijuu.mp3', 'New.mp3', 'Secret.mp3', 'Gone.mp3']),
    );
    expect(result['Kaijuu.mp3'], contains('Try scanning again'));
    expect(result['New.mp3'], contains("Android hasn't listed it"));
    expect(result['Secret.mp3'], contains('starts with a dot'));
    expect(result['Gone.mp3'], contains("can't find the file"));
    expect(unlisted, isNotNull);
  });
}

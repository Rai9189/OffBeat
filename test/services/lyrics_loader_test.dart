import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/services/lyrics_loader.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory dir;

  setUp(() => dir = Directory.systemTemp.createTempSync('offbeat_lrc_'));
  tearDown(() => dir.deleteSync(recursive: true));

  test('loads the .lrc file with the same name as the song', () async {
    File(p.join(dir.path, 'My Song.lrc')).writeAsStringSync('[00:01.00]Hi');

    final lines = await loadLyrics(p.join(dir.path, 'My Song.mp3'));

    expect(lines.single.text, 'Hi');
  });

  test('reads Latin-1 files', () async {
    File(p.join(dir.path, 'old.lrc'))
        .writeAsBytesSync(latin1.encode('[00:01.00]Café'));

    final lines = await loadLyrics(p.join(dir.path, 'old.mp3'));

    expect(lines.single.text, 'Café');
  });

  test('returns nothing when there is no .lrc file', () async {
    expect(await loadLyrics(p.join(dir.path, 'none.mp3')), isEmpty);
  });
}

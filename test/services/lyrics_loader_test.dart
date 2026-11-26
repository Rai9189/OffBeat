import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/services/lyrics_loader.dart';
import 'package:offbeat/services/tag_writer.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory dir;

  setUp(() => dir = Directory.systemTemp.createTempSync('offbeat_lrc_'));
  tearDown(() => dir.deleteSync(recursive: true));

  test('loads the .lrc file with the same name as the song', () async {
    File(p.join(dir.path, 'My Song.lrc')).writeAsStringSync('[00:01.00]Hi');

    final lyrics = await loadLyrics(p.join(dir.path, 'My Song.mp3'));

    expect(lyrics.lines.single.text, 'Hi');
    expect(lyrics.lrcPath, p.join(dir.path, 'My Song.lrc'));
  });

  test('reads Latin-1 files', () async {
    File(p.join(dir.path, 'old.lrc'))
        .writeAsBytesSync(latin1.encode('[00:01.00]Café'));

    final lyrics = await loadLyrics(p.join(dir.path, 'old.mp3'));

    expect(lyrics.lines.single.text, 'Café');
  });

  test('returns nothing when there are no lyrics', () async {
    expect((await loadLyrics(p.join(dir.path, 'none.mp3'))).isEmpty, isTrue);
  });

  test('falls back to the lyrics inside the song file', () async {
    final song = p.join(dir.path, 'tagged.mp3');
    // A bare MPEG frame header, so the tag writer sees a real MP3.
    File(song)
        .writeAsBytesSync([0xFF, 0xFB, 0x90, 0x64, ...List.filled(496, 0)]);
    writeTags(song, const SongTags(lyrics: 'Plain words'));

    final lyrics = await loadLyrics(song);

    expect(lyrics.text, 'Plain words');
    expect(lyrics.lines, isEmpty);
    expect(lyrics.lrcPath, isNull);
  });
}

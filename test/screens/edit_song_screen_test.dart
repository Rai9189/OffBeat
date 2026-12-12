import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/screens/edit_song_screen.dart';
import 'package:offbeat/services/tag_writer.dart';
import 'package:path/path.dart' as p;

void main() {
  test('reads the song file in a background isolate', () async {
    final dir = Directory.systemTemp.createTempSync('offbeat_edit_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = p.join(dir.path, 'song.mp3');
    // Ten silent MPEG-1 Layer III frames.
    final frame = Uint8List(417)..setAll(0, [0xFF, 0xFB, 0x90, 0x64]);
    File(path).writeAsBytesSync([for (var i = 0; i < 10; i++) ...frame]);
    writeTags(path, const SongTags(title: 'Judul'));

    final file = await readSongFile(path);

    expect(file.tags.title, 'Judul');
    expect(file.size, File(path).lengthSync());
  });

  test('your versions keep custom ones; only unused ones can be removed', () {
    final yours = yourVersions(
      presets: const ['Remix', 'Live'],
      kept: const {'Live Jakarta', 'Nightcore Fast'},
      onSongs: const [null, 'remix', 'Nightcore fast', 'Extended'],
      typed: 'Demo',
    );

    expect(yours, [
      (version: 'Demo', removable: false),
      (version: 'Extended', removable: false),
      (version: 'Live Jakarta', removable: true),
      (version: 'Nightcore Fast', removable: false),
    ]);
  });

  test('a year is empty, 0 or 4 digits up to next year', () {
    final now = DateTime(2026, 12, 12);
    for (final ok in ['', ' ', '0', '1999', '2027']) {
      expect(yearProblem(ok, now: now), isNull, reason: ok);
    }
    for (final wrong in ['0042', '42', '999', '2028', '12345']) {
      expect(yearProblem(wrong, now: now), isNotNull, reason: wrong);
    }
  });
}

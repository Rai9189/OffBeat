import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/core/utils/lrc_parser.dart';

void main() {
  group('parseLrc', () {
    test('reads time tags and text, skipping info tags', () {
      final lines = parseLrc('''
[ar:Some Artist]
[ti:Some Song]
[00:12.50]First line
[00:15.05]Second line
''');

      expect(lines, const [
        LyricLine(Duration(seconds: 12, milliseconds: 500), 'First line'),
        LyricLine(Duration(seconds: 15, milliseconds: 50), 'Second line'),
      ]);
    });

    test('supports several time tags per line and sorts by time', () {
      final lines = parseLrc('[01:00.00][00:10.00]Chorus\n[00:30]Verse');

      expect(lines.map((l) => (l.time.inSeconds, l.text)), [
        (10, 'Chorus'),
        (30, 'Verse'),
        (60, 'Chorus'),
      ]);
    });

    test('accepts 3-digit milliseconds and Windows line endings', () {
      final lines = parseLrc('[00:01.234]A\r\n[00:02:5]B\r\n');

      expect(lines.map((l) => l.time.inMilliseconds), [1234, 2500]);
    });

    test('applies the offset tag', () {
      final lines = parseLrc('[offset:+500]\n[00:10.00]Line\n[00:00.20]Intro');

      expect(lines.map((l) => l.time.inMilliseconds), [0, 9500]);
    });

    test('returns nothing for plain text', () {
      expect(parseLrc('Just some words\nwithout times'), isEmpty);
    });
  });

  test('currentLyricIndex finds the line being sung', () {
    const lines = [
      LyricLine(Duration(seconds: 5), 'a'),
      LyricLine(Duration(seconds: 10), 'b'),
      LyricLine(Duration(seconds: 20), 'c'),
    ];

    expect(currentLyricIndex(lines, const Duration(seconds: 1)), -1);
    expect(currentLyricIndex(lines, const Duration(seconds: 5)), 0);
    expect(currentLyricIndex(lines, const Duration(seconds: 15)), 1);
    expect(currentLyricIndex(lines, const Duration(minutes: 3)), 2);
  });
}

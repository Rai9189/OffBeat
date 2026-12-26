import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/core/utils/lrc_parser.dart';

void main() {
  group('addTranslation', () {
    test(
      'pairs plain lyrics verse by verse and flags the verse that is off',
      () {
        const lyrics = 'A1\nA2\n\nB1\nB2';
        expect(translationFit(lyrics, 'a1\na2\n\nb1'), [
          (label: 'A1', lines: 2, translated: 2),
          (label: 'B1', lines: 2, translated: 1),
        ]);
        expect(
          addTranslation(lyrics, 'a1\na2\n\nb1\nb2'),
          'A1\na1\nA2\na2\n\nB1\nb1\nB2\nb2',
        );
      },
    );

    test('gives synced lines their translation at the same time', () {
      const lyrics =
          '[ti:Song]\n[00:01.00]A1\n[00:01.00]old\n[00:02.00]\n'
          '[00:03.00]A2';
      expect(translationFit(lyrics, 'a1\n\na2'), [
        (label: 'A1', lines: 2, translated: 2),
      ]);
      final lines = parseLrc(addTranslation(lyrics, 'a1\n\na2'));
      expect(lines.map((l) => (l.text, l.translation)), [
        ('A1', 'a1'),
        ('', null),
        ('A2', 'a2'),
      ]);
    });
  });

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

  test('a second line at the same time is the translation', () {
    final lines = parseLrc(
      '[00:12.00]夢の中で\n[00:12.00]di dalam mimpi\n[00:15.00]空を\n',
    );
    expect(lines, const [
      LyricLine(Duration(seconds: 12), '夢の中で', translation: 'di dalam mimpi'),
      LyricLine(Duration(seconds: 15), '空を'),
    ]);
  });

  test('shiftLrc moves every time tag, never below zero', () {
    expect(
      shiftLrc('[00:00.30]a\n[01:02.50]b', const Duration(milliseconds: -500)),
      '[00:00.00]a\n[01:02.00]b',
    );
    expect(
      lrcTime(const Duration(minutes: 1, milliseconds: 2340)),
      '[01:02.34]',
    );
  });

  test('stripLrc keeps the words and drops info tags', () {
    expect(stripLrc('[ar:Someone]\n[00:01.00]Hello\nPlain'), [
      'Hello',
      'Plain',
    ]);
  });

  group('moving a translation to other lyrics', () {
    const romaji =
        '[00:10.00]negai tsuzukeru nara\n[00:10.00]if you keep wishing\n'
        '[00:14.00]nan demo dekiru sa\n[00:14.00]you can do anything';

    test('lyricTranslations reads them in order', () {
      expect(lyricTranslations(romaji), [
        'if you keep wishing',
        'you can do anything',
      ]);
      expect(lyricTranslations('[00:01.00]a\n[00:02.00]b'), isNull);
    });

    test('they go under synced lyrics with as many lines', () {
      expect(
        withTranslations('[00:10.50]願い続けるなら\n[00:14.20]何でも出来るさ', [
          'if you keep wishing',
          'you can do anything',
        ]),
        '[00:10.50]願い続けるなら\n[00:10.50]if you keep wishing\n'
        '[00:14.20]何でも出来るさ\n[00:14.20]you can do anything',
      );
    });

    test('and under plain lyrics, verse by verse', () {
      expect(
        withTranslations('一\n二\n\n三', ['one', 'two', 'three']),
        '一\none\n二\ntwo\n\n三\nthree',
      );
    });

    test("not when the lines don't line up", () {
      expect(withTranslations('[00:01.00]一', ['one', 'two']), isNull);
      expect(withTranslations('[00:01.00]一\n[00:02.00]二', ['one', '']), isNull);
    });
  });

  group('withoutTranslations', () {
    test('drops the rows repeating a time, keeps breaks and info', () {
      expect(
        withoutTranslations(
          '[ar:X]\n[00:10.50]願い\n[00:10.50]wish\n[00:12.00]\n'
          '[00:14.20]何でも\n[00:14.20]anything',
        ),
        '[ar:X]\n[00:10.50]願い\n[00:12.00]\n[00:14.20]何でも',
      );
    });

    test('finds the translation however its time is written', () {
      for (final lrc in [
        '[00:12.30]a\n[00:12.300]A',
        '[0:12.30]a\n[00:12.30]A',
        '[00:12.30][00:40.00]a\n[00:12.30]A\n[00:40.00]B',
        '[00:12.30][00:40.00]a\n[00:40.00]B',
      ]) {
        expect(lyricTranslations(lrc), isNotNull, reason: lrc);
        final left = withoutTranslations(lrc);
        expect(parseLrc(left).map((l) => l.translation), everyElement(isNull));
        expect(parseLrc(left).map((l) => l.text), everyElement('a'));
      }
    });

    test('a line only partly at an earlier time stays', () {
      const lrc = '[00:10.00]a\n[00:10.00][00:20.00]b';
      expect(withoutTranslations(lrc), lrc);
    });

    test('plain lyrics only when known to alternate', () {
      expect(withoutTranslations('一\none\n二\ntwo'), '一\none\n二\ntwo');
      expect(
        withoutTranslations('一\none\n二\ntwo\n\n三\nthree', alternating: true),
        '一\n二\n\n三',
      );
    });
  });

  group('retimeLrc', () {
    const lrc = '[00:10.00]one\n[00:10.00]satu\n[00:20.00]two\n[00:30.00]three';

    test('moves one line with its translation', () {
      expect(
        retimeLrc(lrc, const Duration(seconds: 10), const Duration(seconds: 9)),
        '[00:09.00]one\n[00:09.00]satu\n[00:20.00]two\n[00:30.00]three',
      );
    });

    test('and the lines after it, when asked', () {
      expect(
        retimeLrc(
          lrc,
          const Duration(seconds: 20),
          const Duration(milliseconds: 21500),
          after: true,
        ),
        '[00:10.00]one\n[00:10.00]satu\n[00:21.50]two\n[00:31.50]three',
      );
    });

    test('reads times after the offset', () {
      expect(
        retimeLrc(
          '[offset:+500]\n[00:10.50]one',
          const Duration(seconds: 10),
          const Duration(seconds: 11),
        ),
        '[offset:+500]\n[00:11.50]one',
      );
    });
  });

  group('breaks', () {
    test('go in before the next later row', () {
      expect(
        addLrcBreak(
          '[ar:X]\n[00:10.00]one\n[00:20.00]two',
          const Duration(seconds: 15),
        ),
        '[ar:X]\n[00:10.00]one\n[00:15.00]\n[00:20.00]two',
      );
      expect(
        addLrcBreak('[00:10.00]one', const Duration(seconds: 15)),
        '[00:10.00]one\n[00:15.00]',
      );
      final lines = parseLrc(
        addLrcBreak(
          '[00:10.00]one\n[00:20.00]two',
          const Duration(seconds: 15),
        ),
      );
      expect(lines[1], const LyricLine(Duration(seconds: 15), ''));
    });

    test('come out again, leaving lines and other breaks', () {
      expect(
        removeLrcBreak(
          '[00:10.00]one\n[00:15.00]\n[00:20.00]two\n[00:25.00]',
          const Duration(seconds: 15),
        ),
        '[00:10.00]one\n[00:20.00]two\n[00:25.00]',
      );
      expect(
        removeLrcBreak('[00:15.00][00:40.00]', const Duration(seconds: 15)),
        '[00:40.00]',
      );
    });
  });
}

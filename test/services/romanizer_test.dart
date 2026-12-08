import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/services/romanizer.dart';

void main() {
  test('Japanese: a katakana reading becomes romaji, long vowels doubled', () {
    expect(
      romanizeLine('残酷な天使', japanese: true, reading: 'ザンコク ナ テンシ'),
      'zankoku na tenshi',
    );
    expect(romanizeLine('コーヒー', japanese: true), 'koohii');
  });

  test('Japanese without a reading: kana romanized, kanji kept', () {
    expect(romanizeLine('天使のように', japanese: true), '天使noyouni');
  });

  test('Korean, Chinese, Russian and Greek', () {
    expect(romanizeLine('사랑해', japanese: false), 'saranghae');
    expect(romanizeLine('你好', japanese: false), 'nǐ hǎo');
    expect(romanizeLine('Привет', japanese: false), 'Privet');
    expect(romanizeLine('Αγάπη', japanese: false), 'Agapi');
  });

  test('Latin lines stay as they are, and foreign scripts are spotted', () {
    expect(romanizeLine('Hello world', japanese: false), 'Hello world');
    expect(hasForeignScript(['Hello', 'world']), isFalse);
    expect(hasForeignScript(['Hello', 'こんにちは']), isTrue);
    // One Japanese line among many English ones is not enough.
    expect(
      hasForeignScript(['ありがとう', for (var i = 0; i < 9; i++) 'Hello']),
      isFalse,
    );
  });

  test('a fixed reading replaces the word before the line is read', () {
    expect(applyFixes('聖なる剣', {'剣': 'tsurugi'}, true), '聖なるつるぎ');
    // The longer word wins where they overlap.
    expect(applyFixes('未来へ', {'来': 'ku', '未来': 'mirai'}, true), 'みらいへ');
    expect(isKanji('剣'), isTrue);
    expect(isKanji('つ'), isFalse);
  });

  testWidgets('without a dictionary, lines the phone read use its readings', (
    tester,
  ) async {
    // A computer with no Japanese dictionary.
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('offbeat/japanese'),
      (_) async => null,
    );
    final ReadingStore store = (
      get: (lines) async => {
        '剣を握る': ['剣', 'ツルギ', 'を', 'オ', '握る', 'ニギル'],
      },
      put: (_) async {},
    );

    final roman = await romanize(['剣を握る', '空へ'], store: store);

    expect(roman.first, 'tsurugi o nigiru');
    // A line the phone never read: its kana still read, kanji stay.
    expect(roman.last, contains('空'));
  });
}

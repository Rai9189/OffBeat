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

  group('lyrics pasted with romaji lines', () {
    test('original, romaji and translation, three by three', () {
      const text = """
君の声が聞こえた
kimi no koe ga kikoeta
I heard your voice
遠くまで走って行く
tooku made hashitte yuku
Running far away

空へ飛んで行こう
sora e tonde yukou
Let's fly to the sky
未来を書き直せる
mirai wo kakinaoseru
We can rewrite the future
""";
      final split = splitPastedRomaji(text)!;
      expect(split.translated, isTrue);
      expect(
        split.lyrics,
        '君の声が聞こえた\nI heard your voice\n遠くまで走って行く\nRunning far away'
        '\n\n空へ飛んで行こう\nLet\'s fly to the sky\n未来を書き直せる\n'
        'We can rewrite the future',
      );
      expect(split.romaji['空へ飛んで行こう'], 'sora e tonde yukou');
      expect(split.romaji, hasLength(4));
    });

    test('original then romaji, two by two', () {
      const text = """
君の声が聞こえた
kimi no koe ga kikoeta
遠くまで走って行く
tooku made hashitte yuku
空へ飛んで行こう
sora e tonde yukou
未来を書き直せる
mirai wo kakinaoseru
""";
      final split = splitPastedRomaji(text)!;
      expect(split.translated, isFalse);
      expect(split.lyrics.split('\n'), hasLength(4));
      expect(split.romaji['君の声が聞こえた'], 'kimi no koe ga kikoeta');
    });

    test('original with its translation only is left alone', () {
      const text = """
君の声が聞こえた
I heard your voice and it was so clear to me
遠くまで走って行く
Running far away from everything I knew
""";
      expect(splitPastedRomaji(text), isNull);
      expect(splitPastedRomaji('[00:01.00]君の声\nkimi no koe'), isNull);
    });
  });

  test('a whole line given its own romaji keeps it as written', () async {
    final roman = await romanize(
      ['君の声が', 'こえ'],
      fixes: {'君の声が': 'Kimi no koe ga'},
    );
    expect(roman.first, 'Kimi no koe ga');
    expect(roman.last, 'koe');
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

  testWidgets('々 joins the kanji before it and repeats it, voiced', (
    tester,
  ) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('offbeat/japanese'),
      (_) async => null,
    );
    // As the dictionary splits them: 々 on its own, unread.
    final ReadingStore store = (
      get: (lines) async => {
        '星々の下': ['星', 'ホシ', '々', '々', 'の', 'ノ', '下', 'シタ'],
        '山々': ['山', 'ヤマ', '々', '々'],
      },
      put: (_) async {},
    );

    expect(await romanize(['星々の下', '山々'], store: store), [
      'hoshiboshi no shita',
      'yamayama',
    ]);
    // A fix is for the whole word, not every 々.
    expect(
      await romanize(['星々の下', '山々'], store: store, fixes: {'星々': 'hoshihoshi'}),
      ['hoshihoshi no shita', 'yamayama'],
    );
    // The Fix romaji sheet offers 星々 as one word.
    final words = await romajiWords('星々の下', store: store);
    expect(words!.first, (word: '星々', romaji: 'hoshiboshi'));
  });
}

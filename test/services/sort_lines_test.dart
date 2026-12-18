import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/services/sort_lines.dart';

SortedLines sortText(String text) {
  final lines = pastedLines(text);
  return sortLines(lines, guessRoles(lines));
}

void main() {
  test('line by line: original, romaji, translation, with headings', () {
    const text = '''
Kimi no Koe - Someone
[Chorus]
君の声が聞こえた
kimi no koe ga kikoeta
I heard your voice
Oh baby
Oh baby
Oh sayang
遠くまで走って行く
tooku made hashitte yuku
Running far away
''';
    final lines = pastedLines(text);
    expect(guessRoles(lines), [
      LineRole.skip,
      LineRole.skip,
      LineRole.lyrics,
      LineRole.romaji,
      LineRole.translation,
      LineRole.lyrics,
      LineRole.romaji,
      LineRole.translation,
      LineRole.lyrics,
      LineRole.romaji,
      LineRole.translation,
    ]);
    final sorted = sortText(text);
    expect(sorted.check, isEmpty);
    expect(sorted.translated, isTrue);
    expect(
      sorted.lyrics,
      '君の声が聞こえた\nI heard your voice\nOh baby\nOh sayang\n'
      '遠くまで走って行く\nRunning far away',
    );
    expect(sorted.romaji['遠くまで走って行く'], 'tooku made hashitte yuku');
  });

  test('blocks: all the lyrics, then all the romaji, verses kept', () {
    const text = '''
君の声が聞こえた
遠くまで走って行く

空へ飛んで行こう

kimi no koe ga kikoeta
tooku made hashitte yuku
sora e tonde yukou
''';
    final sorted = sortText(text);
    expect(sorted.check, isEmpty);
    expect(sorted.translated, isFalse);
    expect(sorted.lyrics, '君の声が聞こえた\n遠くまで走って行く\n\n空へ飛んで行こう');
    expect(sorted.romaji['空へ飛んで行こう'], 'sora e tonde yukou');
  });

  test('a short run pairs with the lines just above it, and is flagged', () {
    const text = '''
君の声が聞こえた
遠くまで走って行く
tooku made hashitte yuku
''';
    final sorted = sortText(text);
    expect(sorted.check, [3]);
    expect(sorted.romaji, {'遠くまで走って行く': 'tooku made hashitte yuku'});
  });

  test('a role changed by hand is followed', () {
    const text = '君の声\nkimi no koe\nI heard you';
    final lines = pastedLines(text);
    final roles = guessRoles(lines)..[2] = LineRole.skip;
    final sorted = sortLines(lines, roles);
    expect(sorted.lyrics, '君の声');
    expect(sorted.romaji, {'君の声': 'kimi no koe'});
  });

  test('lyrics all in Latin letters are guessed as lyrics, not skipped', () {
    final lines = pastedLines('[Verse 1]\nTest line one\nTest line two');
    expect(guessRoles(lines), [
      LineRole.skip,
      LineRole.lyrics,
      LineRole.lyrics,
    ]);
    expect(
      looksMixed('Test line one\nTest line two\nTest line three'),
      isFalse,
    );
  });

  test('only mixed lyrics are offered for sorting', () {
    expect(looksMixed('君の声\nkimi no koe ga\n遠く\ntooku made yuku'), isTrue);
    expect(looksMixed('君の声\nI heard you\n遠く\nfar away\n空へ'), isTrue);
    expect(looksMixed('君の声が聞こえた\n遠くまで\n空へ\nOh baby'), isFalse);
    expect(looksMixed('[00:01.00]君の声\nkimi no koe'), isFalse);
  });

  test('lines already followed by their translation count as sorted', () {
    const sorted = '君の声\nI heard you\n遠く\nfar away';
    expect(looksMixed(sorted), isFalse);
    expect(looksSorted(sorted), isTrue);
    expect(looksSorted('君の声\n遠く'), isFalse);
    expect(looksSorted('Hello\nWorld'), isFalse);
    expect(looksSorted('[00:01.00]君の声\n[00:01.00]I heard you'), isFalse);
  });

  test('Korean in Latin letters under its line is the romaji', () {
    final roles = guessRoles(
      pastedLines(
        '사랑해\nsaranghae\nI love you\n'
        '보고 싶어\nbogo sipeo\nI miss you',
      ),
    );
    expect(roles, [
      LineRole.lyrics,
      LineRole.romaji,
      LineRole.translation,
      LineRole.lyrics,
      LineRole.romaji,
      LineRole.translation,
    ]);
    // Only a translation under each line stays a translation.
    expect(guessRoles(pastedLines('사랑해\nI love you\n보고 싶어\nI miss you')), [
      LineRole.lyrics,
      LineRole.translation,
      LineRole.lyrics,
      LineRole.translation,
    ]);
  });

  test('original, romaji and translation, three by three, in verses', () {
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
    final sorted = sortText(text);
    expect(sorted.translated, isTrue);
    expect(
      sorted.lyrics,
      '君の声が聞こえた\nI heard your voice\n遠くまで走って行く\nRunning far away'
      '\n\n空へ飛んで行こう\nLet\'s fly to the sky\n未来を書き直せる\n'
      'We can rewrite the future',
    );
    expect(sorted.romaji['空へ飛んで行こう'], 'sora e tonde yukou');
    expect(sorted.romaji, hasLength(4));
  });
}

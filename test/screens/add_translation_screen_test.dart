import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/screens/add_translation_screen.dart';

void main() {
  Future<void> pump(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(home: AddTranslationScreen(lyrics: 'a1\na2\n\nb1')),
    );
  }

  testWidgets('says in words how each verse fits', (tester) async {
    await pump(tester, const Size(400, 800));
    expect(find.text('2 lines'), findsOneWidget);
    expect(find.text('1 line'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'x1\nx2');
    await tester.pump();

    expect(find.text('2 of 2 lines'), findsOneWidget);
    expect(find.text('1 line, the translation has 0'), findsOneWidget);
    expect(
      find.text(
        "1 verse doesn't match. Join or split lines of "
        'the translation until it does.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('a laptop shows every lyric line beside the box', (tester) async {
    await pump(tester, const Size(1400, 900));

    for (final line in ['a1', 'a2', 'b1']) {
      expect(find.text(line), findsOneWidget);
    }
    expect(find.text('Preview'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'x1\nx2\n\ny1');
    await tester.pump();
    expect(find.text('Every line has its translation'), findsOneWidget);
    // Each pasted line shows under the lyric line it goes with (and once
    // more in the box).
    expect(find.text('y1'), findsNWidgets(1));
    expect(find.textContaining('x1'), findsNWidgets(2));
  });

  testWidgets('a line left without its own shows a dash', (tester) async {
    await pump(tester, const Size(1400, 900));
    await tester.enterText(find.byType(TextField), 'x1');
    await tester.pump();
    expect(find.text('—'), findsNWidgets(2));
  });

  test('pasted romaji go to the lines they line up with', () {
    expect(romajiByLine('君の\n声が\n\n空へ', 'kimi no\nkoe ga\n\nsora e'), {
      '君の': 'kimi no',
      '声が': 'koe ga',
      '空へ': 'sora e',
    });
    // Synced lyrics: one verse, in order.
    expect(romajiByLine('[00:01.00]君の\n[00:02.00]声が', 'kimi no\nkoe ga'), {
      '君の': 'kimi no',
      '声が': 'koe ga',
    });
  });

  test('a line sung twice counts twice in "Romaji added for"', () {
    const lyrics = '[00:01.00]君の\n[00:02.00]声が\n[00:03.00]君の';
    final romaji = romajiByLine(lyrics, 'kimi no\nkoe ga\nkimi no');
    expect(romaji, hasLength(2));
    expect(linesWithRomaji(lyrics, romaji), 3);
  });
}

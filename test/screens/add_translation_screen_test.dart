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
    expect(find.text('Lyrics'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'x1\nx2\n\ny1');
    await tester.pump();
    expect(find.text('Every line has its translation'), findsOneWidget);
  });
}

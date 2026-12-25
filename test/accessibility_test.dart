import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/models/song.dart';
import 'package:offbeat/widgets/floating_tabs.dart';
import 'package:offbeat/widgets/sound_sheet.dart';

import 'app_test.dart' show closeApp, pumpApp;

void main() {
  final songs = [
    for (var i = 0; i < 8; i++)
      Song(path: '/$i.mp3', title: 'Song $i', artist: 'Artist $i'),
  ];

  for (final size in [const Size(360, 720), const Size(1280, 800)]) {
    testWidgets('every song and card to press has a name at $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final semantics = tester.ensureSemantics();
      final db = await pumpApp(tester, songs: songs);
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await tester.tap(find.text('Library').last);
      await tester.pumpAndSettle();
      expect(find.text('Song 1'), findsWidgets);
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      semantics.dispose();
      await closeApp(tester, db);
    });
  }

  testWidgets('a screen reader can press the tabs', (tester) async {
    tester.view.physicalSize = const Size(360, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final semantics = tester.ensureSemantics();
    final db = await pumpApp(tester);
    final tab = tester.getSemantics(
      find.descendant(
        of: find.byType(FloatingTabs),
        matching: find.text('Settings'),
      ),
    );
    expect(tab.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    tab.owner!.performAction(tab.id, SemanticsAction.tap);
    await tester.pumpAndSettle();
    expect(find.text('About OffBeat'), findsOneWidget);
    semantics.dispose();
    await closeApp(tester, db);
  });

  testWidgets('the Tab key reaches the backgrounds in Look', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = await pumpApp(tester);
    await tester.tap(find.text('Settings').last);
    await tester.pumpAndSettle();
    final black = find.text('Black');
    var reached = false;
    for (var i = 0; i < 60 && !reached; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      reached = Focus.of(tester.element(black)).hasPrimaryFocus;
    }
    expect(reached, isTrue);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await closeApp(tester, db);
  });

  testWidgets('equalizer bands move by keyboard and screen reader', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    var level = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => EqualizerFader(
              level: level,
              min: -200,
              max: 200,
              label: '60',
              onChanged: (to) => setState(() => level = to),
            ),
          ),
        ),
      ),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    for (var i = 0; i < 4; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
    }
    expect(level, 200);
    final band = tester.getSemantics(find.bySemanticsLabel(RegExp('60 Hz')));
    band.owner!.performAction(band.id, SemanticsAction.decrease);
    await tester.pump();
    expect(level, 100);
    semantics.dispose();
  });
}

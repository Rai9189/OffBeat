import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/models/song.dart';
import 'package:offbeat/providers/database_provider.dart';
import 'package:offbeat/providers/player_provider.dart';
import 'package:offbeat/providers/song_editor_provider.dart';
import 'package:offbeat/services/lyrics_loader.dart';
import 'package:offbeat/services/storage/database.dart';
import 'package:offbeat/widgets/lyrics_view.dart';

/// Keeps what would be written into the song.
class _Editor extends SongEditor {
  _Editor(super.ref);

  static final saved = <String>[];

  @override
  Future<Song> saveLyrics(Song song, String lyrics, {String? lrcPath}) async {
    saved.add(lyrics);
    return song;
  }
}

Future<AppDatabase> pumpLyrics(
  WidgetTester tester,
  String lrc, {
  String? songPath,
}) async {
  final db = AppDatabase(NativeDatabase.memory());
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        positionProvider.overrideWith((ref) => Stream.value(Duration.zero)),
        if (songPath != null) ...[
          currentSongProvider.overrideWithBuild(
            (_, _) => AsyncData(
              Song(path: songPath, title: 'Song', artist: 'Artist'),
            ),
          ),
          songEditorProvider.overrideWith(_Editor.new),
        ],
      ],
      child: MaterialApp(
        home: Scaffold(
          body: LyricsView(lyrics: Lyrics(lrc), songPath: songPath),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return db;
}

/// Taps the [label] button above the lyrics.
/// Taps the script or translation button with [tooltip] (the buttons
/// show signs or words, depending on the room).
Future<void> choose(WidgetTester tester, String tooltip) async {
  await tester.tap(find.byTooltip(tooltip));
  await tester.pumpAndSettle();
}

void main() {
  // No reading dictionary in tests (Kuromoji on Android, MeCab on
  // Windows): kana-only lines still get their romaji.
  setUp(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('offbeat/japanese'),
          (_) async => null,
        ),
  );

  testWidgets('Japanese lyrics switch to romaji, then both', (tester) async {
    final db = await pumpLyrics(tester, '[00:00.00]ありがとう\n[00:05.00]さようなら');
    expect(find.text('ありがとう'), findsOneWidget);

    await choose(tester, 'Romanized');
    expect(find.text('arigatou'), findsOneWidget);
    expect(find.text('ありがとう'), findsNothing);

    await choose(tester, 'Original and romanized');
    expect(find.text('ありがとう'), findsOneWidget);
    expect(find.text('arigatou'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await db.close();
  });

  testWidgets('no script button for lyrics already in Latin letters', (
    tester,
  ) async {
    final db = await pumpLyrics(tester, '[00:00.00]Hello\n[00:05.00]Goodbye');
    expect(find.byTooltip('Original'), findsNothing);
    expect(find.byTooltip('Show translation'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await db.close();
  });

  testWidgets('romaji lyrics offer the original until closed', (tester) async {
    const romaji = [
      'Negai tsuzukeru nara nan demo dekiru sa',
      'Tatakai no kazu dake sono chikara te ni ireru',
      'Nando datte tachiagare',
      'Asai nemuri sameta you ni kizuku',
    ];
    final lrc = [for (final (i, line) in romaji.indexed) '[00:0$i.00]$line']
        .join(String.fromCharCode(10));
    final db = await pumpLyrics(tester, lrc, songPath: 'C:/Music/Kakusei.mp3');
    expect(find.text('Find original'), findsOneWidget);

    await tester.tap(find.byTooltip("Don't show for this song"));
    await tester.pumpAndSettle();
    expect(find.text('Find original'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await db.close();
  });

  testWidgets('English lyrics get no romaji hint', (tester) async {
    final lrc = [
      for (var i = 0; i < 6; i++)
        '[00:0$i.00]And every light was fading on the road back home',
    ].join(String.fromCharCode(10));
    final db = await pumpLyrics(tester, lrc, songPath: 'C:/Music/Song.mp3');
    expect(find.text('Find original'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await db.close();
  });

  testWidgets('a translation shows under its line until 文A hides it', (
    tester,
  ) async {
    final db = await pumpLyrics(
      tester,
      '[00:00.00]Hello\n[00:00.00]Halo\n[00:05.00]Goodbye',
    );
    expect(find.text('Hello'), findsOneWidget);
    expect(find.text('Halo'), findsOneWidget);

    await choose(tester, 'Hide translation');
    expect(find.text('Halo'), findsNothing);
    expect(find.text('Hello'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await db.close();
  });

  testWidgets('Edit takes only the translation away, with Undo', (
    tester,
  ) async {
    _Editor.saved.clear();
    const lrc = '[00:00.00]Hello\n[00:00.000]Halo\n[00:05.00]Goodbye';
    final db = await pumpLyrics(tester, lrc, songPath: '/music/song.mp3');

    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    expect(find.text('Remove my romaji'), findsNothing);
    await tester.tap(find.text('Remove translation'));
    await tester.pumpAndSettle();
    expect(_Editor.saved.last, '[00:00.00]Hello\n[00:05.00]Goodbye');

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(_Editor.saved.last, lrc);

    await tester.pumpWidget(const SizedBox());
    await db.close();
  });

  testWidgets('Edit fixes the timing of the line being sung', (tester) async {
    _Editor.saved.clear();
    final db = await pumpLyrics(
      tester,
      '[00:00.00]Hello\n[00:05.00]Goodbye',
      songPath: '/music/song.mp3',
    );
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    // Nothing translated: nothing to take away.
    expect(find.text('Remove translation'), findsNothing);
    await tester.tap(find.text("Fix this line's timing"));
    await tester.pumpAndSettle();
    await tester.tap(find.text('+0.5'));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(_Editor.saved.single, '[00:00.50]Hello\n[00:05.00]Goodbye');

    await tester.pumpWidget(const SizedBox());
    await db.close();
  });

  testWidgets('Edit puts my romaji back to the automatic one', (tester) async {
    final db = await pumpLyrics(
      tester,
      '[00:00.00]剣だ\n[00:05.00]さようなら',
      songPath: '/music/song.mp3',
    );
    await tester.longPress(find.text('剣だ'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fix romaji'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Tsurugi da yo');
    await tester.tap(find.text('Save line'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove my romaji'));
    await tester.pumpAndSettle();
    expect(find.text('Tsurugi da yo'), findsNothing);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(find.text('Tsurugi da yo'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await db.close();
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('Edit and every button fit a small phone, text ×$scale', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      final db = await pumpLyrics(
        tester,
        '[00:00.00]ありがとう\n[00:00.00]Thanks\n[00:05.00]さようなら',
        songPath: '/music/song.mp3',
      );
      // Just outside the pill still counts as a tap on it.
      final pill = tester.getRect(find.byTooltip('Romanized'));
      await tester.tapAt(pill.bottomCenter + const Offset(0, 4));
      await tester.pumpAndSettle();
      expect(find.text('arigatou'), findsOneWidget);
      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      expect(find.text('Find other lyrics'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());
      await db.close();
    });
  }

  testWidgets('a kanji fixed by hand reads that way in the romaji', (
    tester,
  ) async {
    final db = await pumpLyrics(
      tester,
      '[00:00.00]剣だ\n[00:05.00]さようなら',
      songPath: '/music/song.mp3',
    );

    await tester.longPress(find.text('剣だ'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fix romaji'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilterChip, '剣'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'tsurugi');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save word'));
    await tester.pumpAndSettle();

    // Saving turns romaji on, so the fix shows.
    expect(find.textContaining('tsurugi'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await db.close();
  });

  testWidgets('a whole line typed by hand is its romaji as written', (
    tester,
  ) async {
    final db = await pumpLyrics(
      tester,
      '[00:00.00]剣だ\n[00:05.00]さようなら',
      songPath: '/music/song.mp3',
    );

    await tester.longPress(find.text('剣だ'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fix romaji'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Tsurugi da yo');
    await tester.tap(find.text('Save line'));
    await tester.pumpAndSettle();

    expect(find.text('Tsurugi da yo'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await db.close();
  });

  testWidgets('a word fixed in a line typed by hand shows', (tester) async {
    final db = await pumpLyrics(
      tester,
      '[00:00.00]剣だ\n[00:05.00]さようなら',
      songPath: '/music/song.mp3',
    );

    await tester.longPress(find.text('剣だ'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fix romaji'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Ken da yo');
    await tester.tap(find.text('Save line'));
    await tester.pumpAndSettle();
    expect(find.text('Ken da yo'), findsOneWidget);

    // A word fixed later replaces the line typed by hand, so it shows.
    await tester.longPress(find.text('剣だ'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fix romaji'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilterChip, '剣'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'tsurugi');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save word'));
    await tester.pumpAndSettle();
    expect(find.text('Ken da yo'), findsNothing);
    expect(find.textContaining('tsurugi'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await db.close();
  });
}

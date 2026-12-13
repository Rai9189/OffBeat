import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/core/utils/song_filter.dart';
import 'package:offbeat/models/song.dart';
import 'package:offbeat/providers/database_provider.dart';
import 'package:offbeat/providers/song_editor_provider.dart';
import 'package:offbeat/services/storage/database.dart';
import 'package:offbeat/widgets/letter_scroller.dart';
import 'package:offbeat/widgets/song_list.dart';
import 'package:offbeat/widgets/song_tile.dart';

void main() {
  testWidgets('a large library only builds the visible rows', (tester) async {
    final songs = [
      for (var i = 0; i < 600; i++)
        Song(path: '/music/$i.mp3', title: 'Song $i', artist: 'Artist'),
    ];

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(body: SongList(songs: songs)),
        ),
      ),
    );

    expect(find.text('Song 0'), findsOneWidget);
    expect(tester.widgetList(find.byType(SongTile)).length, lessThan(40));

    await tester.fling(
      find.byType(CustomScrollView),
      const Offset(0, -20000),
      5000,
    );
    await tester.pumpAndSettle();

    expect(find.text('Song 0'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows the empty text when there are no songs', (tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: SongList(songs: [], empty: Text('Nothing here')),
          ),
        ),
      ),
    );

    expect(find.text('Nothing here'), findsOneWidget);
  });

  testWidgets('long-press selects songs; back stops selecting', (tester) async {
    final songs = [
      for (var i = 0; i < 3; i++)
        Song(path: '/music/$i.mp3', title: 'Song $i', artist: 'Artist'),
    ];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [_memoryDatabase()],
        child: MaterialApp(
          home: Scaffold(body: SongList(songs: songs)),
        ),
      ),
    );
    expect(find.text('Play'), findsOneWidget);

    await tester.longPress(find.text('Song 0'));
    await tester.pump(const Duration(milliseconds: 400)); // the bars open
    expect(find.text('1 selected'), findsOneWidget);
    expect(find.text('Play'), findsNothing);

    await tester.tap(find.text('Song 2'));
    await tester.pump();
    expect(find.text('2 selected'), findsOneWidget);

    await tester.tap(find.byTooltip('Cancel'));
    await tester.pump();
    expect(find.text('Play'), findsOneWidget);

    // The select button starts selecting before any song is ticked.
    await tester.tap(find.byTooltip('Select songs'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400)); // the bars open
    expect(find.text('0 selected'), findsOneWidget);
  });

  testWidgets('deletes the selected songs after the confirmation', (
    tester,
  ) async {
    final editor = _FakeEditor();
    final songs = [
      for (var i = 0; i < 3; i++)
        Song(path: '/music/$i.mp3', title: 'Song $i', artist: 'Artist'),
    ];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          _memoryDatabase(),
          songEditorProvider.overrideWithValue(editor),
        ],
        child: MaterialApp(
          home: Scaffold(body: SongList(songs: songs)),
        ),
      ),
    );
    await tester.longPress(find.text('Song 0'));
    await tester.pump(const Duration(milliseconds: 400)); // the bars open
    await tester.tap(find.text('Song 2'));
    await tester.pump();

    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    // The sheet names the songs that go.
    expect(find.textContaining('Delete 2 songs from this'), findsOneWidget);
    expect(find.text('Song 0'), findsWidgets);
    await tester.tap(find.widgetWithText(FilledButton, 'Delete 2 songs'));
    await tester.pumpAndSettle();

    expect(editor.deleted, ['/music/0.mp3', '/music/2.mp3']);
    expect(find.text('Play'), findsOneWidget);
  });

  testWidgets('a song is deleted from its ⋮ menu, after the menu closed', (
    tester,
  ) async {
    final editor = _FakeEditor();
    final songs = [
      for (var i = 0; i < 2; i++)
        Song(path: '/music/$i.mp3', title: 'Song $i', artist: 'Artist'),
    ];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          _memoryDatabase(),
          songEditorProvider.overrideWithValue(editor),
        ],
        child: MaterialApp(
          home: Scaffold(body: SongList(songs: songs)),
        ),
      ),
    );

    await tester.tap(find.byTooltip('More').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete from device'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete 1 song'));
    await tester.pumpAndSettle();

    expect(editor.deleted, ['/music/0.mp3']);
    // Lets the menu's database streams close before the test ends.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('Select all, then hide instead of deleting', (tester) async {
    final editor = _FakeEditor();
    final songs = [
      for (var i = 0; i < 5; i++)
        Song(path: '/music/$i.mp3', title: 'Song $i', artist: 'Artist'),
    ];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          _memoryDatabase(),
          songEditorProvider.overrideWithValue(editor),
        ],
        child: MaterialApp(
          home: Scaffold(body: SongList(songs: songs)),
        ),
      ),
    );
    await tester.tap(find.byTooltip('Select songs'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400)); // the bars open
    await tester.tap(find.text('Select all'));
    await tester.pump();
    expect(find.text('5 selected'), findsOneWidget);

    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(find.text('+2 more'), findsOneWidget);
    await tester.tap(find.text('Hide from library instead'));
    await tester.pumpAndSettle();

    expect(editor.deleted, isNull);
    expect(find.textContaining('Hid 5 songs'), findsOneWidget);
  });

  testWidgets('the letter strip shows while scrolling and jumps', (
    tester,
  ) async {
    final songs = [
      for (final word in ['Apple', 'Mango', 'Zebra'])
        for (var i = 0; i < 40; i++)
          Song(path: '/$word$i', title: '$word $i', artist: 'Artist'),
    ];
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: SongList(songs: songs, letterOf: (song) => song.title[0]),
          ),
        ),
      ),
    );

    // Hidden until the list scrolls.
    final strip = find.byType(AnimatedOpacity);
    expect(tester.widget<AnimatedOpacity>(strip).opacity, 0);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -100));
    await tester.pump();
    expect(tester.widget<AnimatedOpacity>(strip).opacity, 1);

    await tester.drag(find.text('Z'), const Offset(0, 4));
    await tester.pump();
    expect(find.text('Zebra 0'), findsOneWidget);
    expect(find.text('Apple 0'), findsNothing);

    // Fades out a moment after letting go.
    await tester.pump(const Duration(seconds: 2));
    expect(tester.widget<AnimatedOpacity>(strip).opacity, 0);
  });

  testWidgets('laptop: no strip; dragging the scroll bar shows the letter', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    final songs = [
      for (final word in ['Apple', 'Mango', 'Zebra'])
        for (var i = 0; i < 40; i++)
          Song(path: '/$word$i', title: '$word $i', artist: 'Artist'),
    ];
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: SongList(songs: songs, letterOf: (song) => song.title[0]),
          ),
        ),
      ),
    );
    expect(find.byType(LetterScroller), findsNothing);

    // A drag (as the scroll bar's) shows the letter at the top.
    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(CustomScrollView)),
    );
    await gesture.moveBy(const Offset(0, -40));
    await gesture.moveBy(const Offset(0, -40));
    await tester.pump();
    expect(find.byType(LetterBubble), findsOneWidget);
    expect(find.text('A'), findsOneWidget);

    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.byType(LetterBubble), findsNothing);
    debugDefaultTargetPlatformOverride = null;
  });

  test('songAtOffset: the row at a scroll offset', () {
    expect(songAtOffset(0, 56, 10), 0);
    expect(songAtOffset(120, 56, 10), 2);
    expect(songAtOffset(9999, 56, 10), 9);
    expect(songAtOffset(-5, 56, 10), 0);
    expect(songAtOffset(100, 0, 10), 0);
  });

  test('strip letters follow the sort', () {
    const song = Song(
      path: '/Music/(Live) Echo.mp3',
      title: '(Live) Echo',
      artist: 'Édith',
    );
    expect(sortLetter(song, const SortOptions()), 'L');
    expect(sortLetter(song, const SortOptions(symbolsLast: true)), '#');
    expect(sortLetter(song, const SortOptions(by: SongSort.artist)), 'E');
    expect(sortLetter(song, const SortOptions(by: SongSort.album)), '#');
    expect(sortLetter(song, const SortOptions(by: SongSort.folder)), 'M');
    expect(sortLetter(song, const SortOptions(by: SongSort.duration)), isNull);
  });
}

/// The glass bars read settings from the database.
Override _memoryDatabase() {
  final db = AppDatabase(NativeDatabase.memory());
  addTearDown(db.close);
  return databaseProvider.overrideWithValue(db);
}

class _FakeEditor implements SongEditor {
  List<String>? deleted;

  @override
  Future<int> delete(List<Song> songs) async {
    deleted = [for (final song in songs) song.path];
    return 0;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

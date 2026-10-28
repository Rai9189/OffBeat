import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/models/song.dart';
import 'package:offbeat/providers/song_editor_provider.dart';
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
            body: SongList(songs: [], emptyText: 'Nothing here'),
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
        child: MaterialApp(
          home: Scaffold(body: SongList(songs: songs)),
        ),
      ),
    );
    expect(find.text('Play'), findsOneWidget);

    await tester.longPress(find.text('Song 0'));
    await tester.pump();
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
        overrides: [songEditorProvider.overrideWithValue(editor)],
        child: MaterialApp(
          home: Scaffold(body: SongList(songs: songs)),
        ),
      ),
    );
    await tester.longPress(find.text('Song 0'));
    await tester.pump();
    await tester.tap(find.text('Song 2'));
    await tester.pump();

    await tester.tap(find.byTooltip('Delete from device'));
    await tester.pumpAndSettle();
    expect(find.text('Delete 2 songs?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();

    expect(editor.deleted, ['/music/0.mp3', '/music/2.mp3']);
    expect(find.text('Play'), findsOneWidget);
  });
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

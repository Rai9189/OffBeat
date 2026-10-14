import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/models/song.dart';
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

    await tester.fling(find.byType(ListView), const Offset(0, -20000), 5000);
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
}

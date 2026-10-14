import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/models/song.dart';
import 'package:offbeat/widgets/song_tile.dart';

void main() {
  const song = Song(
    path: '/music/song.mp3',
    title: 'My Song',
    artist: 'My Artist',
    duration: Duration(minutes: 4, seconds: 5),
  );

  Future<void> pumpTile(WidgetTester tester, {bool isCurrent = false}) {
    return tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SongTile(song: song, isCurrent: isCurrent),
        ),
      ),
    );
  }

  testWidgets('shows title, artist and duration', (tester) async {
    await pumpTile(tester);

    expect(find.text('My Song'), findsOneWidget);
    expect(find.text('My Artist'), findsOneWidget);
    expect(find.text('4:05'), findsOneWidget);
  });

  testWidgets('shows an equalizer icon for the current song', (tester) async {
    await pumpTile(tester, isCurrent: true);

    expect(find.byIcon(Icons.equalizer), findsOneWidget);
    expect(find.text('4:05'), findsNothing);
  });
}

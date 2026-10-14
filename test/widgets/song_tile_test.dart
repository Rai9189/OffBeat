import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/models/song.dart';
import 'package:offbeat/widgets/equalizer_indicator.dart';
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
    expect(find.text('My Artist · 4:05'), findsOneWidget);
    expect(find.byType(EqualizerIndicator), findsNothing);
  });

  testWidgets('shows an equalizer for the current song', (tester) async {
    await pumpTile(tester, isCurrent: true);

    expect(find.byType(EqualizerIndicator), findsOneWidget);
  });

  testWidgets('heart button reflects and toggles favorite', (tester) async {
    var toggled = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SongTile(
            song: song.copyWith(isFavorite: true),
            onToggleFavorite: () => toggled = true,
          ),
        ),
      ),
    );

    expect(find.byIcon(Icons.favorite), findsOneWidget);
    await tester.tap(find.byIcon(Icons.favorite));
    expect(toggled, isTrue);
  });
}

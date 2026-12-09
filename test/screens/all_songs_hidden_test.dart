import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/models/song.dart';
import 'package:offbeat/providers/library_provider.dart';
import 'package:offbeat/screens/library_screen.dart';

void main() {
  Widget app(List<Song> songs) => ProviderScope(
    overrides: [allSongsProvider.overrideWith((ref) => Stream.value(songs))],
    child: const MaterialApp(
      home: Scaffold(body: EmptyLibrary(isScanning: false)),
    ),
  );

  testWidgets('every song hidden: says so, no Welcome', (tester) async {
    await tester.pumpWidget(
      app([
        for (var i = 0; i < 3; i++)
          Song(path: '/music/$i.mp3', title: 'Song $i'),
      ]),
    );
    await tester.pumpAndSettle();
    expect(find.text('All your songs are hidden'), findsOneWidget);
    expect(find.textContaining('3 songs are hidden'), findsOneWidget);
    expect(find.text('Show hidden songs'), findsOneWidget);
    expect(find.text('Welcome to OffBeat'), findsNothing);
  });

  testWidgets('no songs at all: the Welcome', (tester) async {
    await tester.pumpWidget(app(const []));
    await tester.pumpAndSettle();
    expect(find.text('Welcome to OffBeat'), findsOneWidget);
    expect(find.text('All your songs are hidden'), findsNothing);
  });
}

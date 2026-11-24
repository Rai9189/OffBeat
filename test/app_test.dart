import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/app.dart';
import 'package:offbeat/models/song.dart';
import 'package:offbeat/providers/online_provider.dart';
import 'package:offbeat/providers/database_provider.dart';
import 'package:offbeat/providers/play_count_provider.dart';
import 'package:offbeat/providers/playback_memory_provider.dart';
import 'package:offbeat/services/storage/database.dart';
import 'package:offbeat/services/storage/song_repository.dart';

Future<AppDatabase> pumpApp(
  WidgetTester tester, {
  List<Song> songs = const [],
}) async {
  final db = AppDatabase(NativeDatabase.memory());
  if (songs.isNotEmpty) {
    await tester.runAsync(() => SongRepository(db).sync(songs));
  }
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        // Needs the real audio player; not available in widget tests.
        playbackMemoryProvider.overrideWithValue(null),
        playCountProvider.overrideWithValue(null),
      ],
      child: const OffBeatApp(),
    ),
  );
  await tester.pumpAndSettle();
  return db;
}

/// Unmounts the app and lets drift's stream queries close before the test
/// ends.
Future<void> closeApp(WidgetTester tester, AppDatabase db) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
  await db.close();
}

void main() {
  testWidgets('app starts on Home, showing how to add music', (tester) async {
    final db = await pumpApp(tester);

    // The page title and the navigation tab.
    expect(find.text('Home'), findsNWidgets(2));
    expect(find.text('No music yet'), findsOneWidget);
    expect(find.text('Scan my music'), findsOneWidget);
    expect(find.text('Choose music folder'), findsOneWidget);
    expect(find.byType(NavigationBar), findsOneWidget);

    await closeApp(tester, db);
  });

  testWidgets('wide windows get a sidebar and no mini player', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final db = await pumpApp(tester);

    expect(find.text('OffBeat'), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.byType(NavigationRail), findsNothing);
    // The player bar waits for a song, like the mini player.
    expect(find.byTooltip('Full player'), findsNothing);

    await closeApp(tester, db);
  });

  testWidgets('a phone on its side gets the slim sidebar', (tester) async {
    tester.view.physicalSize = const Size(900, 400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final db = await pumpApp(tester);

    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);

    await closeApp(tester, db);
  });

  testWidgets('Home shelves open an album, and Settings opens a category', (
    tester,
  ) async {
    final db = await pumpApp(
      tester,
      songs: const [
        Song(path: '/m/01.mp3', title: 'One', artist: 'Ann', album: 'Blue'),
        Song(path: '/m/02.mp3', title: 'Two', artist: 'Ann', album: 'Blue'),
      ],
    );

    expect(find.text('Recently added'), findsOneWidget);
    await tester.tap(find.text('Blue').first);
    await tester.pumpAndSettle();
    expect(find.text('Ann'), findsWidgets);
    // The row, and its sleeve with the title printed on it.
    expect(find.text('Two'), findsWidgets);

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Performance'));
    await tester.pumpAndSettle();
    expect(find.text('Reduce blur'), findsOneWidget);

    await closeApp(tester, db);
  });

  testWidgets('scrolling down folds the tab bar, the tab button unfolds it', (
    tester,
  ) async {
    final db = await pumpApp(
      tester,
      songs: [
        for (var i = 0; i < 40; i++)
          Song(path: '/m/$i.mp3', title: 'Song $i', artist: 'Ann'),
      ],
    );
    await tester.tap(find.byIcon(Icons.library_music_outlined));
    await tester.pumpAndSettle();

    await tester.drag(find.text('Song 0'), const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar), findsNothing);

    await tester.tap(find.byTooltip('Show tabs'));
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar), findsOneWidget);

    await closeApp(tester, db);
  });

  testWidgets('Replay shows on Home after a play and tells it as cards', (
    tester,
  ) async {
    const song = Song(
      path: '/m/1.mp3',
      title: 'Only',
      artist: 'Ann',
      duration: Duration(minutes: 3),
    );
    final db = await pumpApp(tester, songs: const [song]);
    await tester.runAsync(() => SongRepository(db).addPlay(song.path));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Replay').first);
    // Not pumpAndSettle: the cards move on by themselves until the end.
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('of music, about 1 play'), findsOneWidget);

    // Skips ahead to the next card.
    await tester.tapAt(const Offset(700, 300));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('different songs'), findsNothing);
    expect(find.text('song'), findsOneWidget);

    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    await closeApp(tester, db);
  });

  testWidgets(
    'online features: off by default, the switch shows YouTube',
    // Hidden until YouTube streaming works again (see onlineFeaturesReady).
    skip: !onlineFeaturesReady,
    (tester) async {
      final db = await pumpApp(
        tester,
        songs: [const Song(path: '/m/1.mp3', title: 'Local', artist: 'Ann')],
      );
      await tester.runAsync(
        () => SongRepository(db).saveOnline(
          Song.youtube(videoId: 'abc', title: 'Bo - Online', channel: 'Bo'),
        ),
      );
      await tester.pumpAndSettle();
      // Offline: no YouTube search, and the saved online song stays hidden.
      expect(find.text('Search YouTube'), findsNothing);
      expect(find.text('Online'), findsNothing);

      await tester.tap(find.byIcon(Icons.settings_outlined));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Online features'));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.home_outlined));
      await tester.pumpAndSettle();
      expect(find.text('Search YouTube'), findsOneWidget);
      expect(find.text('Online'), findsWidgets);

      await closeApp(tester, db);
    },
  );
}

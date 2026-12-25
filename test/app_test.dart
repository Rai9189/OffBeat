import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/app.dart';
import 'package:offbeat/models/song.dart';
import 'package:offbeat/widgets/floating_tabs.dart';
import 'package:offbeat/widgets/player_shortcuts.dart';
import 'package:offbeat/providers/database_provider.dart';
import 'package:offbeat/providers/library_provider.dart';
import 'package:offbeat/providers/play_count_provider.dart';
import 'package:offbeat/providers/playback_memory_provider.dart';
import 'package:offbeat/providers/player_provider.dart';
import 'package:offbeat/providers/power_provider.dart';
import 'package:offbeat/providers/song_sound_provider.dart';
import 'package:offbeat/providers/trash_provider.dart';
import 'package:offbeat/providers/update_provider.dart';
import 'package:offbeat/services/storage/database.dart';
import 'package:offbeat/services/storage/settings_repository.dart';
import 'package:offbeat/services/storage/song_repository.dart';
import 'package:offbeat/services/update_install.dart';
import 'package:offbeat/services/updater.dart';
import 'package:offbeat/services/windows_media.dart';

Future<AppDatabase> pumpApp(
  WidgetTester tester, {
  List<Song> songs = const [],
  Release? release,
  bool playing = false,
  bool popup = true,
}) async {
  final db = AppDatabase(NativeDatabase.memory());
  if (songs.isNotEmpty) {
    await tester.runAsync(() => SongRepository(db).sync(songs));
  }
  if (!popup) {
    await tester.runAsync(() => SettingsRepository(db).setUpdatePopup(false));
  }
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        if (playing) playingProvider.overrideWithValue(true),
        // Needs the real audio player; not available in widget tests.
        playbackMemoryProvider.overrideWithValue(null),
        songSoundProvider.overrideWith(_NoSongSound.new),
        playCountProvider.overrideWithValue(null),
        mediaFavoriteProvider.overrideWithValue(null),
        lyricsAheadProvider.overrideWithValue(null),
        // Windows' media controls need the real player too.
        windowsMediaProvider.overrideWithValue(null),
        clipPlayerProvider.overrideWithValue(null),
        updateInstallerProvider.overrideWith((ref) => _NoInstaller()),
        trashSweepProvider.overrideWithValue(null),
        latestReleaseProvider.overrideWithValue(
          () async => release ?? (throw const SocketException('offline')),
        ),
      ],
      child: const OffBeatApp(),
    ),
  );
  await tester.pumpAndSettle();
  return db;
}

/// Files can't be read in widget tests' made-up time.
class _NoInstaller extends UpdateInstaller {
  _NoInstaller() : super('unused');

  @override
  Future<String?> takeResult() async => null;

  @override
  Future<void> clear() async {}

  @override
  Future<String> download(
    ReleaseFile file, {
    void Function(double progress)? progress,
    CancelToken? cancel,
  }) async {
    progress?.call(0.5);
    await Future<void>.delayed(const Duration(seconds: 5));
    return 'x';
  }
}

/// Speed and pitch by song follow the real player; there's none in widget tests.
class _NoSongSound extends SongSoundNotifier {
  @override
  bool build() => false;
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
    expect(find.text('Welcome to OffBeat'), findsOneWidget);
    expect(find.text('Scan my music'), findsOneWidget);
    expect(find.text('Choose music folder'), findsOneWidget);
    expect(find.byType(FloatingTabs), findsOneWidget);

    await closeApp(tester, db);
  });

  testWidgets('wide windows get a sidebar and no mini player', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final db = await pumpApp(tester);

    expect(find.text('OffBeat'), findsOneWidget);
    expect(find.byType(FloatingTabs), findsNothing);
    expect(find.byType(NavigationRail), findsNothing);
    // The player bar waits for a song, like the mini player.
    expect(find.byTooltip('Full player'), findsNothing);

    await closeApp(tester, db);
  });

  for (final (name, size, letters) in [
    ('phone', const Size(360, 720), 1.0),
    ('phone with big letters', const Size(360, 720), 1.3),
    ('phone on its side', const Size(900, 400), 1.0),
    ('laptop', const Size(1280, 800), 1.0),
  ]) {
    testWidgets('a new version pops up on a $name until closed', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = letters;
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      addTearDown(tester.view.reset);
      final db = await pumpApp(
        tester,
        release: (
          version: '99.0.0',
          notes: "## What's new\n- Trash\n## Install\n- secret",
          file: null,
        ),
      );
      expect(find.text('OffBeat 99.0.0 is available'), findsOneWidget);
      expect(find.text('Update'), findsOneWidget);
      expect(find.text('Later'), findsOneWidget);
      expect(find.text('•  Trash'), findsOneWidget);
      expect(find.textContaining('secret'), findsNothing);

      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(find.text('Update'), findsNothing);
      // Coming back to the app soon after doesn't bring it back.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Update'), findsNothing);
      await closeApp(tester, db);
    });
  }

  testWidgets('Update downloads in the pop-up, or behind it', (tester) async {
    final db = await pumpApp(
      tester,
      release: (
        version: '99.0.0',
        notes: '- Trash',
        file: (name: 'x', url: 'x', bytes: 40 << 20, sha256: 'x'),
      ),
    );
    expect(find.text('Download: 40 MB'), findsOneWidget);
    await tester.tap(find.text('Update'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Downloading 20 of 40 MB'), findsOneWidget);
    await tester.tap(find.text('Hide'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('Downloading'), findsNothing);

    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('OffBeat 99.0.0 is ready to install'), findsOneWidget);
    await tester.tap(find.text('See'));
    await tester.pumpAndSettle();
    expect(find.text('Restart now'), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    await closeApp(tester, db);
  }, skip: !Platform.isWindows);

  testWidgets('no pop-up over the music, but Settings tells', (tester) async {
    final db = await pumpApp(
      tester,
      release: (version: '99.0.0', notes: '', file: null),
      playing: true,
    );
    expect(find.text('Update'), findsNothing);
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('99.0.0 available'),
      100,
      scrollable: find.byType(Scrollable).last,
    );
    await closeApp(tester, db);
  });

  testWidgets('without pop-ups a short message leads to it', (tester) async {
    final db = await pumpApp(
      tester,
      release: (version: '99.0.0', notes: '', file: null),
      playing: true,
      popup: false,
    );
    expect(find.text('OffBeat 99.0.0 is available'), findsOneWidget);
    expect(find.text('Update'), findsNothing);
    await tester.tap(find.text('See'));
    await tester.pumpAndSettle();
    expect(find.text('Update'), findsOneWidget);
    await tester.tap(find.text('Later'));
    await tester.pumpAndSettle();
    expect(find.text('Update'), findsNothing);
    await closeApp(tester, db);
  });

  testWidgets('About tells of a new version, and why a check failed', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = await pumpApp(tester);
    expect(find.textContaining('is available'), findsNothing);
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('About OffBeat'));
    await tester.pumpAndSettle();
    // The daily look failed quietly; the one asked for says why.
    expect(find.text('Not checked yet'), findsOneWidget);
    await tester.tap(find.text('Check for updates'));
    await tester.pumpAndSettle();
    expect(find.textContaining('No internet connection'), findsOneWidget);

    expect(find.textContaining('once a day for updates'), findsOneWidget);
    expect(find.text('Pop-up for new versions'), findsOneWidget);
    await closeApp(tester, db);
  });

  testWidgets('a phone on its side gets the slim sidebar', (tester) async {
    tester.view.physicalSize = const Size(900, 400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final db = await pumpApp(tester);

    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(FloatingTabs), findsNothing);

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
    // The songs are under the album's header, numbered.
    await tester.scrollUntilVisible(
      find.text('Two'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Two'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Performance & storage'));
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
    expect(find.byType(FloatingTabs), findsNothing);

    await tester.tap(find.byTooltip('Show tabs'));
    await tester.pumpAndSettle();
    expect(find.byType(FloatingTabs), findsOneWidget);

    await closeApp(tester, db);
  });

  testWidgets('a mouse wheel folds the tab bar after three clicks down, and '
      'one up brings it back', (tester) async {
    final db = await pumpApp(
      tester,
      songs: [
        for (var i = 0; i < 40; i++)
          Song(path: '/m/$i.mp3', title: 'Song $i', artist: 'Ann'),
      ],
    );
    await tester.tap(find.byIcon(Icons.library_music_outlined));
    await tester.pumpAndSettle();

    final mouse = TestPointer(1, PointerDeviceKind.mouse);
    mouse.hover(tester.getCenter(find.text('Song 0')));
    // One click at Windows' usual 3 lines, on a screen at 125%.
    Future<void> click(int way) async {
      await tester.sendEventToBinding(mouse.scroll(Offset(0, 80.0 * way)));
      await tester.pumpAndSettle();
    }

    await click(1);
    await click(1);
    expect(find.byType(FloatingTabs), findsOneWidget);
    await click(1);
    expect(find.byType(FloatingTabs), findsNothing);

    await click(-1);
    expect(find.byType(FloatingTabs), findsOneWidget);

    // Back and forth doesn't add up.
    await click(1);
    await click(1);
    await click(-1);
    await click(1);
    await click(1);
    expect(find.byType(FloatingTabs), findsOneWidget);
    await click(1);
    expect(find.byType(FloatingTabs), findsNothing);

    // Opened by its button, the clicks before it no longer count.
    await tester.tap(find.byTooltip('Show tabs'));
    await tester.pumpAndSettle();
    await click(1);
    expect(find.byType(FloatingTabs), findsOneWidget);

    await closeApp(tester, db);
  });

  testWidgets('laptop: a mouse wheel closes the search after three clicks and '
      'one back opens it', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = await pumpApp(
      tester,
      songs: [
        for (var i = 0; i < 80; i++)
          Song(path: '/m/$i.mp3', title: 'Song $i', artist: 'Ann'),
      ],
    );
    await tester.tap(find.byIcon(Icons.library_music_outlined).first);
    await tester.pumpAndSettle();

    final field = find.byType(TextField);
    double shown() => tester
        .getSize(
          find.ancestor(of: field, matching: find.byType(ClipRect)).first,
        )
        .height;
    final list = tester
        .state<ScrollableState>(
          find.ancestor(of: field, matching: find.byType(Scrollable)).first,
        )
        .position;
    final mouse = TestPointer(1, PointerDeviceKind.mouse);
    mouse.hover(const Offset(700, 400));
    Future<void> click(int way) async {
      await tester.sendEventToBinding(mouse.scroll(Offset(0, 80.0 * way)));
      await tester.pumpAndSettle();
    }

    final whole = shown();
    expect(whole, greaterThan(50));
    await click(1);
    await click(1);
    expect(shown(), whole);
    // The third closes it, over a moment rather than at once.
    await tester.sendEventToBinding(mouse.scroll(const Offset(0, 80)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 125));
    expect(shown(), inExclusiveRange(0, whole));
    await tester.pumpAndSettle();
    expect(shown(), 0);

    // One click back opens it whole, and it stays.
    await click(-1);
    expect(shown(), whole);
    await tester.pump(const Duration(seconds: 1));
    expect(shown(), whole);

    // Opened from the keyboard far down: the list stays where it is, and
    // the field stays while it is typed in.
    for (var i = 0; i < 5; i++) {
      await click(1);
    }
    expect(shown(), 0);
    final offset = list.pixels;
    tester.widget<TextField>(field).focusNode!.requestFocus();
    await tester.pumpAndSettle();
    expect(shown(), whole);
    expect(list.pixels, offset);
    for (var i = 0; i < 4; i++) {
      await click(1);
    }
    expect(shown(), whole);

    await closeApp(tester, db);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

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
    expect(find.text('1 play · 1 song · 1 artist · 1 day'), findsOneWidget);

    // Skips ahead: one day of plays is too few for the listening clock, so
    // the top artist comes next. A wide window shows the story in a frame,
    // with a button beside it.
    await tester.tap(find.byTooltip('Next'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Your top artist'), findsOneWidget);
    expect(find.text('1 play · 1 song'), findsOneWidget);

    // The arrow keys move between cards, not through the song.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('1 play · 1 song · 1 artist · 1 day'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Your top artist'), findsOneWidget);

    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    await closeApp(tester, db);
  });

  testWidgets('the laptop Library is a table; a column header sorts it', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = await pumpApp(
      tester,
      songs: const [
        Song(
          path: '/m/1.mp3',
          title: 'Alpha',
          artist: 'Ann',
          album: 'Zed',
          duration: Duration(minutes: 5),
        ),
        Song(
          path: '/m/2.mp3',
          title: 'Beta',
          artist: 'Bo',
          album: 'Ant',
          duration: Duration(minutes: 2),
        ),
      ],
    );
    await tester.tap(find.text('Library').first);
    await tester.pumpAndSettle();
    expect(find.text('ALBUM'), findsOneWidget);
    double top(String title) => tester.getTopLeft(find.text(title)).dy;
    expect(top('Alpha'), lessThan(top('Beta')));

    await tester.tap(find.text('ALBUM'));
    await tester.pumpAndSettle();
    expect(top('Beta'), lessThan(top('Alpha')));

    await closeApp(tester, db);
  });

  testWidgets('Library chips browse albums and folders; search groups', (
    tester,
  ) async {
    final db = await pumpApp(
      tester,
      songs: const [
        Song(
          path: '/m/a/1.mp3',
          title: 'Gajah',
          artist: 'Tulus',
          album: 'Gajah',
        ),
        Song(
          path: '/m/a/2.mp3',
          title: 'Pamit',
          artist: 'Tulus',
          album: 'Monokrom',
        ),
        Song(
          path: '/m/b/3.mp3',
          title: 'Evaluasi',
          artist: 'Hindia',
          album: 'Menari',
        ),
      ],
    );
    await tester.tap(find.text('Library').first);
    await tester.pumpAndSettle();
    // Count with total time, sort named in the top bar.
    expect(find.text('3 songs'), findsOneWidget);
    expect(find.text('Title'), findsOneWidget);

    await tester.tap(find.text('Albums'));
    await tester.pumpAndSettle();
    expect(find.text('Monokrom'), findsWidgets);
    expect(find.text('Menari'), findsWidgets);

    await tester.tap(find.text('Folders'));
    await tester.pumpAndSettle();
    expect(find.text('a'), findsOneWidget);
    expect(find.text('b'), findsOneWidget);

    // Searching songs shows the matching artist first.
    await tester.tap(find.text('Songs'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'tulus');
    await tester.pumpAndSettle();
    // The chip, and the section above the songs.
    expect(find.text('Artists'), findsNWidgets(2));
    expect(find.text('2 songs'), findsOneWidget);
    expect(find.text('Evaluasi'), findsNothing);

    await closeApp(tester, db);
  });

  testWidgets('Back goes to Home first, then asks before leaving', (
    tester,
  ) async {
    final db = await pumpApp(tester);
    await tester.tap(find.text('Library').first);
    await tester.pumpAndSettle();
    expect(find.text('Welcome to OffBeat'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    // Home's title and its tab.
    expect(find.text('Home'), findsNWidgets(2));

    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.text('Press back again to exit'), findsOneWidget);

    await closeApp(tester, db);
  });

  testWidgets('swiping moves between the tabs', (tester) async {
    final db = await pumpApp(tester);
    expect(find.text('Home'), findsNWidgets(2));

    await tester.fling(find.byType(PageView), const Offset(-300, 0), 1500);
    await tester.pumpAndSettle();
    // The Library's title and its tab.
    expect(find.text('Library'), findsNWidgets(2));
    expect(find.text('Home'), findsOneWidget);

    await closeApp(tester, db);
  });

  testWidgets('an open page stays open when the window turns narrow and back', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = await pumpApp(tester);

    pagesNavigatorKey.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: TextField(key: Key('page'))),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('page')), 'typed');

    // Snapped to half the screen: the phone layout, the page still on top
    // with what was typed.
    tester.view.physicalSize = const Size(700, 800);
    await tester.pumpAndSettle();
    expect(find.byType(FloatingTabs), findsNothing);
    expect(find.text('typed'), findsOneWidget);

    tester.view.physicalSize = const Size(1280, 800);
    await tester.pumpAndSettle();
    expect(find.text('typed'), findsOneWidget);

    // Narrow again: Back closes the page first, then the tabs show.
    tester.view.physicalSize = const Size(700, 800);
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('typed'), findsNothing);
    expect(find.byType(FloatingTabs), findsOneWidget);

    await closeApp(tester, db);
  });
}

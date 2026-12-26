import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/models/song.dart';
import 'package:offbeat/providers/database_provider.dart';
import 'package:offbeat/screens/edit_song_screen.dart';
import 'package:offbeat/services/storage/database.dart';
import 'package:offbeat/services/tag_writer.dart';
import 'package:path/path.dart' as p;

void main() {
  test('reads the song file in a background isolate', () async {
    final dir = Directory.systemTemp.createTempSync('offbeat_edit_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = p.join(dir.path, 'song.mp3');
    // Ten silent MPEG-1 Layer III frames.
    final frame = Uint8List(417)..setAll(0, [0xFF, 0xFB, 0x90, 0x64]);
    File(path).writeAsBytesSync([for (var i = 0; i < 10; i++) ...frame]);
    writeTags(path, const SongTags(title: 'Judul'));

    final file = await readSongFile(path);

    expect(file.tags.title, 'Judul');
    expect(file.size, File(path).lengthSync());
  });

  // Over the whole window, as from the full player: only there Flutter reads
  // the page's name, and a Windows path in it kept the page from opening.
  testWidgets('Edit all lyrics opens the lyrics, and Back returns', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1900, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final dir = Directory.systemTemp.createTempSync('offbeat_edit_');
    addTearDown(() => dir.deleteSync(recursive: true));
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => dir.path,
        );
    final path = p.join(dir.path, 'song.mp3');
    final frame = Uint8List(417)..setAll(0, [0xFF, 0xFB, 0x90, 0x64]);
    File(path).writeAsBytesSync([for (var i = 0; i < 10; i++) ...frame]);
    writeTags(path, const SongTags(title: 'Judul', lyrics: '[00:01.00]one'));
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          navigatorKey: navigator,
          home: const Scaffold(body: Text('Player')),
        ),
      ),
    );
    navigator.currentState!.push(
      EditSongScreen.route(
        Song(path: path, title: 'Judul', artist: 'A'),
        openLyrics: true,
      ),
    );
    // The file is read for real, in an isolate.
    for (
      var i = 0;
      i < 100 && find.byTooltip('Remove…').evaluate().isEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pump(const Duration(seconds: 1));
    expect(find.byTooltip('Remove…'), findsOneWidget);
    expect(find.text('Edit song'), findsNothing);

    await tester.tap(find.byType(BackButton));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Player'), findsOneWidget);
    expect(find.text('Edit song'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  test('your versions keep custom ones; only unused ones can be removed', () {
    final yours = yourVersions(
      presets: const ['Remix', 'Live'],
      kept: const {'Live Jakarta', 'Nightcore Fast'},
      onSongs: const [null, 'remix', 'Nightcore fast', 'Extended'],
      typed: 'Demo',
    );

    expect(yours, [
      (version: 'Demo', removable: false),
      (version: 'Extended', removable: false),
      (version: 'Live Jakarta', removable: true),
      (version: 'Nightcore Fast', removable: false),
    ]);
  });

  test('a year is empty, 0 or 4 digits up to next year', () {
    final now = DateTime(2026, 12, 12);
    for (final ok in ['', ' ', '0', '1999', '2027']) {
      expect(yearProblem(ok, now: now), isNull, reason: ok);
    }
    for (final wrong in ['0042', '42', '999', '2028', '12345']) {
      expect(yearProblem(wrong, now: now), isNotNull, reason: wrong);
    }
  });
}

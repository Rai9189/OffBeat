import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/models/song.dart';
import 'package:offbeat/providers/database_provider.dart';
import 'package:offbeat/providers/library_provider.dart';
import 'package:offbeat/services/library_scanner.dart';
import 'package:offbeat/services/storage/database.dart';
import 'package:offbeat/services/storage/settings_repository.dart';
import 'package:offbeat/services/storage/song_repository.dart';

/// Finds no files, like storage that isn't ready yet.
class _EmptyScanner extends LibraryScanner {
  int scans = 0;

  @override
  Future<List<Song>> scan(
    List<String> folders, {
    String? coverDir,
    Map<String, Song> known = const {},
    bool reread = true,
    ScanProgress? onProgress,
  }) async {
    scans++;
    return [];
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('hidden songs and songs in hidden folders are left out', () {
    final songs = [
      for (final path in ['/a/1.mp3', '/a/2.mp3', '/b/3.mp3', '/c/4.mp3'])
        Song.fromPath(path),
    ];
    final visible = visibleSongs(songs, {'/a/2.mp3'}, {'/b'});
    expect(visible.map((s) => s.path), ['/a/1.mp3', '/c/4.mp3']);
    expect(visibleSongs(songs, {}, {}), same(songs));
  });

  test('a quiet rescan that finds nothing keeps the library', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => '/cache',
        );
    final db = AppDatabase(NativeDatabase.memory());
    final songs = SongRepository(db);
    await songs.sync([
      const Song(path: '/music/a.mp3', title: 'A', artist: 'Artist'),
    ]);
    await SettingsRepository(db).setMusicFolders(['/music']);

    final scanner = _EmptyScanner();
    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        libraryScannerProvider.overrideWithValue(scanner),
      ],
    );
    addTearDown(() async {
      container.dispose();
      await db.close();
    });

    // Opening the library starts the quiet rescan.
    container.read(libraryProvider);
    await pumpEventQueue();

    expect(scanner.scans, 1);
    expect(container.read(libraryProvider).isScanning, isFalse);
    expect(container.read(libraryProvider).message, isNull);
    expect(await songs.watchAll().first, hasLength(1));
  });
}

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/models/repeat_mode.dart';
import 'package:offbeat/models/song.dart';
import 'package:offbeat/services/storage/database.dart';
import 'package:offbeat/services/storage/playlist_repository.dart';
import 'package:offbeat/services/storage/settings_repository.dart';
import 'package:offbeat/services/storage/song_repository.dart';

void main() {
  late AppDatabase db;
  late SongRepository songs;
  late PlaylistRepository playlists;
  late SettingsRepository settings;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    songs = SongRepository(db);
    playlists = PlaylistRepository(db);
    settings = SettingsRepository(db);
  });

  tearDown(() => db.close());

  Song song(String name, {String artist = 'Artist'}) =>
      Song(path: '/music/$name.mp3', title: name, artist: artist);

  group('SongRepository.sync', () {
    test('adds new songs sorted by title', () async {
      final result = await songs.sync([song('b'), song('A')]);

      expect((result.added, result.removed), (2, 0));
      expect(result.moved, isEmpty);
      expect((await songs.getAll()).map((s) => s.title), ['A', 'b']);
    });

    test('keeps favorite and added date, updates tags', () async {
      await songs.sync([song('a')], now: DateTime(2026, 1, 1));
      await songs.setFavorite('/music/a.mp3', true);

      await songs.sync([
        song('a', artist: 'New Artist'),
      ], now: DateTime(2026, 2, 2));

      final saved = (await songs.getAll()).single;
      expect(saved.isFavorite, isTrue);
      expect(saved.artist, 'New Artist');
      expect(saved.addedAt, DateTime(2026, 1, 1));
    });

    test('removes songs that are gone, also from playlists', () async {
      await songs.sync([song('a'), song('b')]);
      final id = await playlists.create('Mix');
      await playlists.addSong(id, '/music/a.mp3');

      final result = await songs.sync([song('b')]);

      expect((result.added, result.removed), (0, 1));
      expect((await songs.getAll()).map((s) => s.title), ['b']);
      expect(await playlists.watchSongs(id).first, isEmpty);
    });

    Song sized(String name, int size) => Song(
      path: '/music/$name.mp3',
      title: name,
      artist: 'Artist',
      size: size,
      duration: const Duration(minutes: 3),
    );

    test('a file renamed outside keeps favorite, playlist and plays', () async {
      await songs.sync([sized('a', 100), sized('b', 200)]);
      await songs.setFavorite('/music/a.mp3', true);
      final id = await playlists.create('Mix');
      await playlists.addSong(id, '/music/a.mp3');
      await songs.addPlay('/music/a.mp3');

      final result = await songs.sync([sized('renamed', 100), sized('b', 200)]);

      expect(result.moved, [('/music/a.mp3', '/music/renamed.mp3')]);
      expect((result.added, result.removed), (0, 0));
      final moved = (await songs.getAll()).firstWhere(
        (s) => s.path == '/music/renamed.mp3',
      );
      expect(moved.isFavorite, isTrue);
      expect(moved.title, 'renamed');
      expect((await playlists.watchSongs(id).first).single.path, moved.path);
      expect(await songs.watchRecentlyPlayed().first, [moved.path]);
    });

    test('look-alike files are not taken for a rename', () async {
      await songs.sync([sized('a', 100)]);
      await songs.setFavorite('/music/a.mp3', true);

      final result = await songs.sync([sized('x', 100), sized('y', 100)]);

      expect(result.moved, isEmpty);
      expect((result.added, result.removed), (2, 1));
      expect((await songs.getAll()).any((s) => s.isFavorite), isFalse);
    });
  });

  group('SongRepository.update', () {
    test('a renamed song keeps its favorite and its playlist spot', () async {
      await songs.sync([song('a'), song('b')], now: DateTime(2026, 1, 1));
      await songs.setFavorite('/music/a.mp3', true);
      final id = await playlists.create('Mix');
      await playlists.addSong(id, '/music/a.mp3');
      await playlists.addSong(id, '/music/b.mp3');

      await songs.update(
        const Song(path: '/music/new.mp3', title: 'New', artist: 'X'),
        oldPath: '/music/a.mp3',
      );

      final all = await songs.getAll();
      expect(all.map((s) => s.path), ['/music/b.mp3', '/music/new.mp3']);
      final renamed = all.last;
      expect(renamed.isFavorite, isTrue);
      expect(renamed.addedAt, DateTime(2026, 1, 1));
      expect((await playlists.watchSongs(id).first).map((s) => s.path), [
        '/music/new.mp3',
        '/music/b.mp3',
      ]);
    });

    test('delete drops songs and their playlist entries', () async {
      await songs.sync([song('a'), song('b')]);
      final id = await playlists.create('Mix');
      await playlists.addSong(id, '/music/a.mp3');

      await songs.delete(['/music/a.mp3']);

      expect((await songs.getAll()).map((s) => s.title), ['b']);
      expect(await playlists.watchSongs(id).first, isEmpty);
    });

    Song sized(String name, int size) => Song(
      path: '/music/$name.mp3',
      title: name,
      artist: 'Artist',
      size: size,
      duration: const Duration(minutes: 3),
    );

    test('a file renamed outside keeps favorite, playlist and plays', () async {
      await songs.sync([sized('a', 100), sized('b', 200)]);
      await songs.setFavorite('/music/a.mp3', true);
      final id = await playlists.create('Mix');
      await playlists.addSong(id, '/music/a.mp3');
      await songs.addPlay('/music/a.mp3');

      final result = await songs.sync([sized('renamed', 100), sized('b', 200)]);

      expect(result.moved, [('/music/a.mp3', '/music/renamed.mp3')]);
      expect((result.added, result.removed), (0, 0));
      final moved = (await songs.getAll()).firstWhere(
        (s) => s.path == '/music/renamed.mp3',
      );
      expect(moved.isFavorite, isTrue);
      expect(moved.title, 'renamed');
      expect((await playlists.watchSongs(id).first).single.path, moved.path);
      expect(await songs.watchRecentlyPlayed().first, [moved.path]);
    });

    test('look-alike files are not taken for a rename', () async {
      await songs.sync([sized('a', 100)]);
      await songs.setFavorite('/music/a.mp3', true);

      final result = await songs.sync([sized('x', 100), sized('y', 100)]);

      expect(result.moved, isEmpty);
      expect((result.added, result.removed), (2, 1));
      expect((await songs.getAll()).any((s) => s.isFavorite), isFalse);
    });
  });

  group('PlaylistRepository', () {
    setUp(() => songs.sync([song('a'), song('b'), song('c')]));

    test('creates, renames and deletes playlists', () async {
      final id = await playlists.create('  Road trip ');
      expect((await playlists.watchAll().first).single.name, 'Road trip');

      await playlists.rename(id, 'Chill');
      expect((await playlists.watch(id).first)!.name, 'Chill');

      await playlists.delete(id);
      expect(await playlists.watchAll().first, isEmpty);
      expect(await playlists.watch(id).first, isNull);
    });

    test('adds songs at the end and ignores duplicates', () async {
      final id = await playlists.create('Mix');

      expect(await playlists.addSong(id, '/music/b.mp3'), isTrue);
      expect(await playlists.addSong(id, '/music/a.mp3'), isTrue);
      expect(await playlists.addSong(id, '/music/b.mp3'), isFalse);

      final titles = (await playlists.watchSongs(id).first).map((s) => s.title);
      expect(titles, ['b', 'a']);
      expect((await playlists.watchAll().first).single.songCount, 2);
    });

    test('reorders and removes songs', () async {
      final id = await playlists.create('Mix');
      for (final name in ['a', 'b', 'c']) {
        await playlists.addSong(id, '/music/$name.mp3');
      }

      await playlists.reorder(id, [
        '/music/c.mp3',
        '/music/a.mp3',
        '/music/b.mp3',
      ]);
      await playlists.removeSong(id, '/music/a.mp3');

      final titles = (await playlists.watchSongs(id).first).map((s) => s.title);
      expect(titles, ['c', 'b']);
    });

    test(
      'reordering only the shown songs keeps the hidden ones after',
      () async {
        final id = await playlists.create('Mix');
        for (final name in ['a', 'b', 'c']) {
          await playlists.addSong(id, '/music/$name.mp3');
        }

        // b is hidden (say, by a hidden folder).
        await playlists.reorder(id, ['/music/c.mp3', '/music/a.mp3']);

        final titles = (await playlists.watchSongs(id).first).map(
          (s) => s.title,
        );
        expect(titles, ['c', 'a', 'b']);
      },
    );

    test('lists empty playlists with a count of zero', () async {
      await playlists.create('Empty');

      expect((await playlists.watchAll().first).single.songCount, 0);
      expect((await playlists.watchAll().first).single.coverPath, isNull);
    });

    test('uses the cover of the first song that has one', () async {
      await songs.sync([
        song('a'),
        Song(path: '/music/b.mp3', title: 'b', coverPath: '/covers/b.jpg'),
        Song(path: '/music/c.mp3', title: 'c', coverPath: '/covers/c.jpg'),
      ]);
      final id = await playlists.create('Mix');
      for (final name in ['a', 'c', 'b']) {
        await playlists.addSong(id, '/music/$name.mp3');
      }

      expect(
        (await playlists.watchAll().first).single.coverPath,
        '/covers/c.jpg',
      );
    });
  });

  group('SettingsRepository', () {
    test('romaji fixes follow a renamed song', () async {
      await settings.setRomajiFixes('/a.mp3', {'剣': 'tsurugi'});

      await settings.moveRomajiFixes('/a.mp3', '/a.m4a');

      expect(await settings.getRomajiFixes('/a.m4a'), {'剣': 'tsurugi'});
      expect(await settings.getRomajiFixes('/a.mp3'), isEmpty);
    });

    test('has sensible defaults', () async {
      expect(await settings.getMusicFolders(), isEmpty);
      expect(await settings.getHiddenFolders(), isEmpty);
      expect(await settings.getLastSongPath(), isNull);
      expect(await settings.getLastPosition(), Duration.zero);
      expect(await settings.getShuffle(), isFalse);
      expect(await settings.getRepeatMode(), PlayerRepeatMode.off);
      expect(await settings.getThemeMode(), 'dark');
      expect(await settings.getSkin(), isNull);
      expect(await settings.getAccent(), isNull);
      expect(await settings.getAccentFromCover(), isFalse);
      expect(await settings.getSpeed(), 1);
      expect(await settings.getPitch(), 0);
      expect(await settings.getSongSound('/music/a.mp3'), isNull);
      expect(await settings.getFade(), Duration.zero);
    });

    test('stores and reads values', () async {
      await settings.setMusicFolders(['/music', '/download']);
      await settings.setHiddenFolders({'/music/ringtones'});
      await settings.setLastPlayed('/music/a.mp3', const Duration(seconds: 42));
      await settings.setShuffle(true);
      await settings.setRepeatMode(PlayerRepeatMode.one);
      await settings.setThemeMode('light');
      await settings.setSkin('neon');
      await settings.setAccent(0xFF00E5FF);
      await settings.setAccentFromCover(true);
      await settings.setSpeed(1.25);
      await settings.setPitch(3);
      await settings.setSongSound('/music/a.mp3', (
        speed: 1.25,
        pitch: -2,
        formant: 0,
        natural: true,
      ));
      await settings.setFade(const Duration(seconds: 3));

      expect(await settings.getMusicFolders(), ['/music', '/download']);
      expect(await settings.getHiddenFolders(), {'/music/ringtones'});
      expect(await settings.getLastSongPath(), '/music/a.mp3');
      expect(await settings.getLastPosition(), const Duration(seconds: 42));
      expect(await settings.getShuffle(), isTrue);
      expect(await settings.getRepeatMode(), PlayerRepeatMode.one);
      expect(await settings.getThemeMode(), 'light');
      expect(await settings.getSkin(), 'neon');
      expect(await settings.getAccent(), 0xFF00E5FF);
      expect(await settings.getAccentFromCover(), isTrue);
      expect(await settings.getSpeed(), 1.25);
      expect(await settings.getPitch(), 3);
      expect(await settings.getSongSound('/music/a.mp3'), (
        speed: 1.25,
        pitch: -2.0,
        formant: 0.0,
        natural: true,
      ));
      expect(await settings.getFade(), const Duration(seconds: 3));
    });

    test('the download folder is kept once chosen', () async {
      expect(await settings.getDownloadFolder(), isNull);
      await settings.setDownloadFolder(r'D:\Musik');
      expect(await settings.getDownloadFolder(), r'D:\Musik');
    });

    test("a song's speed, pitch, formant and natural vocals move with it, and can be forgotten", () async {
      await settings.setSongSound('/music/a.mp3', (
        speed: 0.9,
        pitch: 3,
        formant: 2,
        natural: false,
      ));
      await settings.moveSongSound('/music/a.mp3', '/music/b.mp3');
      expect(await settings.getSongSound('/music/a.mp3'), isNull);
      expect(await settings.getSongSound('/music/b.mp3'), (
        speed: 0.9,
        pitch: 3.0,
        formant: 2.0,
        natural: false,
      ));

      await settings.setSongSound('/music/b.mp3', null);
      expect(await settings.getSongSound('/music/b.mp3'), isNull);
    });

    test('every kept song sound is read at once, by path', () async {
      expect(await settings.getAllSongSounds(), isEmpty);
      await settings.setSpeed(1.2); // Not a song's.
      await settings.setSongSound('/music/a.mp3', (
        speed: 1,
        pitch: 3,
        formant: 0,
        natural: true,
      ));
      await settings.setSongSound('/music/b.mp3', (
        speed: 0.8,
        pitch: -2,
        formant: 1,
        natural: false,
      ));
      expect(await settings.getAllSongSounds(), {
        '/music/a.mp3': (speed: 1.0, pitch: 3.0, formant: 0.0, natural: true),
        '/music/b.mp3': (speed: 0.8, pitch: -2.0, formant: 1.0, natural: false),
      });
    });
  });

  test('counts plays and keeps them through a rescan', () async {
    await songs.sync([song('a')]);
    await songs.addPlay('/music/a.mp3');
    await songs.addPlay('/music/a.mp3');
    await songs.sync([song('a')]);

    expect((await songs.getAll()).single.playCount, 2);
  });

  test('upgrading from version 4 adds the play indexes', () async {
    Future<Set<String>> indexes(AppDatabase db) async => {
      for (final row
          in await db
              .customSelect(
                "SELECT name FROM sqlite_master WHERE type = 'index' "
                "AND tbl_name = 'plays'",
              )
              .get())
        row.read<String>('name'),
    };
    expect(await indexes(db), containsAll(['plays_by_song', 'plays_by_date']));

    // A version 4 database: the plays table without its indexes.
    final old = AppDatabase(
      NativeDatabase.memory(
        setup: (raw) {
          raw.execute('''
            CREATE TABLE songs (path TEXT NOT NULL PRIMARY KEY,
              title TEXT NOT NULL, version TEXT, artist TEXT NOT NULL,
              album TEXT, duration_ms INTEGER, cover_path TEXT,
              added_at INTEGER NOT NULL,
              is_favorite INTEGER NOT NULL DEFAULT 0, year INTEGER,
              size_bytes INTEGER, play_count INTEGER NOT NULL DEFAULT 0);
            CREATE TABLE playlists (id INTEGER NOT NULL PRIMARY KEY
              AUTOINCREMENT, name TEXT NOT NULL, created_at INTEGER NOT NULL);
            CREATE TABLE playlist_songs (playlist_id INTEGER NOT NULL,
              song_path TEXT NOT NULL, position INTEGER NOT NULL,
              PRIMARY KEY (playlist_id, song_path));
            CREATE TABLE settings (key TEXT NOT NULL PRIMARY KEY,
              value TEXT NOT NULL);
            CREATE TABLE plays (id INTEGER NOT NULL PRIMARY KEY
              AUTOINCREMENT, song_path TEXT NOT NULL,
              played_at INTEGER NOT NULL);
            PRAGMA user_version = 4;
          ''');
        },
      ),
    );
    expect(await indexes(old), containsAll(['plays_by_song', 'plays_by_date']));
    // And the Trash, new in version 8.
    expect(await old.select(old.trashedSongs).get(), isEmpty);
    await old.close();
  });

  test(
    'shows names tidied: no " - Topic", no artist in the title, no year 0',
    () async {
      await songs.sync([
        const Song(
          path: '/music/x.mp3',
          title: 'adore - did i tell u',
          artist: 'adore',
          album: 'Rin - Topic',
          year: 0,
        ),
      ]);
      final song = (await songs.getAll()).single;
      expect(song.title, 'did i tell u');
      expect(song.album, 'Rin');
      expect(song.year, isNull);
    },
  );

  test('plays of songs not in the library are not counted', () async {
    await songs.addPlay('/music/nope.mp3');
    expect(await songs.watchRecentlyPlayed().first, isEmpty);
  });

  test('recently played lists each song once, latest first', () async {
    await songs.sync([song('a'), song('b')]);
    await songs.addPlay('/music/a.mp3', at: DateTime(2026, 1, 1));
    await songs.addPlay('/music/b.mp3', at: DateTime(2026, 1, 2));
    await songs.addPlay('/music/a.mp3', at: DateTime(2026, 1, 3));

    expect(await songs.watchRecentlyPlayed().first, [
      '/music/a.mp3',
      '/music/b.mp3',
    ]);
  });

  test(
    'upgrading from version 1 keeps songs, favorites and playlists',
    () async {
      final old = AppDatabase(
        NativeDatabase.memory(
          setup: (raw) {
            raw.execute('''
            CREATE TABLE songs (path TEXT NOT NULL PRIMARY KEY,
              title TEXT NOT NULL, artist TEXT NOT NULL, album TEXT,
              duration_ms INTEGER, cover_path TEXT,
              added_at INTEGER NOT NULL,
              is_favorite INTEGER NOT NULL DEFAULT 0);
            CREATE TABLE playlists (id INTEGER PRIMARY KEY AUTOINCREMENT,
              name TEXT NOT NULL, created_at INTEGER NOT NULL);
            CREATE TABLE playlist_songs (playlist_id INTEGER NOT NULL,
              song_path TEXT NOT NULL, position INTEGER NOT NULL,
              PRIMARY KEY (playlist_id, song_path));
            CREATE TABLE settings (key TEXT NOT NULL PRIMARY KEY,
              value TEXT NOT NULL);
            INSERT INTO songs VALUES ('/music/a.mp3', 'A', 'Artist', NULL,
              1000, NULL, 0, 1);
            INSERT INTO playlists VALUES (1, 'Mix', 0);
            INSERT INTO playlist_songs VALUES (1, '/music/a.mp3', 0);
            PRAGMA user_version = 1;
          ''');
          },
        ),
      );
      addTearDown(old.close);

      final song = (await SongRepository(old).getAll()).single;
      expect(song.title, 'A');
      expect(song.isFavorite, isTrue);
      expect(song.playCount, 0);
      expect(song.size, isNull);
      expect(
        (await PlaylistRepository(old).watchSongs(1).first).single.path,
        '/music/a.mp3',
      );
    },
  );

  test(
    'upgrading from version 2 keeps play counts and reads songs again',
    () async {
      final old = AppDatabase(
        NativeDatabase.memory(
          setup: (raw) {
            raw.execute('''
            CREATE TABLE songs (path TEXT NOT NULL PRIMARY KEY,
              title TEXT NOT NULL, artist TEXT NOT NULL, album TEXT,
              duration_ms INTEGER, cover_path TEXT,
              added_at INTEGER NOT NULL,
              is_favorite INTEGER NOT NULL DEFAULT 0,
              year INTEGER, size_bytes INTEGER,
              play_count INTEGER NOT NULL DEFAULT 0);
            CREATE TABLE playlists (id INTEGER PRIMARY KEY AUTOINCREMENT,
              name TEXT NOT NULL, created_at INTEGER NOT NULL);
            CREATE TABLE playlist_songs (playlist_id INTEGER NOT NULL,
              song_path TEXT NOT NULL, position INTEGER NOT NULL,
              PRIMARY KEY (playlist_id, song_path));
            CREATE TABLE settings (key TEXT NOT NULL PRIMARY KEY,
              value TEXT NOT NULL);
            INSERT INTO songs VALUES ('/music/a.mp3', 'A', 'Artist', NULL,
              1000, NULL, 0, 1, 2020, 4000, 7);
            INSERT INTO playlists VALUES (1, 'Mix', 0);
            INSERT INTO playlist_songs VALUES (1, '/music/a.mp3', 0);
            PRAGMA user_version = 2;
          ''');
          },
        ),
      );
      addTearDown(old.close);

      final song = (await SongRepository(old).getAll()).single;
      expect(song.isFavorite, isTrue);
      expect(song.playCount, 7);
      expect(song.version, isNull);
      // No size: the next scan reads the file again and finds its version.
      expect(song.size, isNull);
      expect(
        (await PlaylistRepository(old).watchSongs(1).first).single.path,
        '/music/a.mp3',
      );
    },
  );
}

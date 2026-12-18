import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/models/song.dart';
import 'package:offbeat/services/playlist_transfer.dart';
import 'package:offbeat/services/storage/database.dart';
import 'package:offbeat/services/storage/playlist_repository.dart';
import 'package:offbeat/services/storage/settings_repository.dart';
import 'package:offbeat/services/storage/song_repository.dart';

void main() {
  late AppDatabase phoneDb;
  late AppDatabase laptopDb;

  setUp(() {
    phoneDb = AppDatabase(NativeDatabase.memory());
    laptopDb = AppDatabase(NativeDatabase.memory());
  });

  tearDown(() async {
    await phoneDb.close();
    await laptopDb.close();
  });

  test('moves playlists to a device with different paths', () async {
    // Phone library and playlist.
    await SongRepository(phoneDb).sync(const [
      Song(path: '/storage/Music/a.mp3', title: 'A', artist: 'X'),
      Song(path: '/storage/Music/b.mp3', title: 'B', artist: 'Y'),
      Song(path: '/storage/Music/c.mp3', title: 'C', artist: 'Z'),
    ]);
    final phonePlaylists = PlaylistRepository(phoneDb);
    final id = await phonePlaylists.create('Road trip');
    await phonePlaylists.addSong(id, '/storage/Music/b.mp3');
    await phonePlaylists.addSong(id, '/storage/Music/a.mp3');
    await phonePlaylists.addSong(id, '/storage/Music/c.mp3');

    final json = await PlaylistTransfer(phoneDb).exportJson();

    // Laptop: a.mp3 has the same name, b was renamed (same tags), c is missing.
    const laptopSongs = [
      Song(path: r'C:\Music\a.mp3', title: 'A', artist: 'X'),
      Song(path: r'C:\Music\renamed.mp3', title: 'b', artist: 'y'),
    ];
    await SongRepository(laptopDb).sync(laptopSongs);
    final laptopPlaylists = PlaylistRepository(laptopDb);

    final result = await PlaylistTransfer(laptopDb)
        .importJson(json, laptopSongs);

    expect((result.playlists, result.songs, result.missing), (1, 2, 1));
    final imported = (await laptopPlaylists.watchAll().first).single;
    expect(imported.name, 'Road trip');
    final paths = (await laptopPlaylists.watchSongs(imported.id).first).map(
      (s) => s.path,
    );
    expect(paths, [r'C:\Music\renamed.mp3', r'C:\Music\a.mp3']);
  });

  test('importing the same file twice merges instead of doubling', () async {
    const songs = [
      Song(path: '/m/a.mp3', title: 'A', artist: 'X'),
      Song(path: '/m/b.mp3', title: 'B', artist: 'Y'),
    ];
    await SongRepository(laptopDb).sync(songs);
    final playlists = PlaylistRepository(laptopDb);
    // Already here with one of the two songs.
    final id = await playlists.create('chill ');
    await playlists.addSong(id, '/m/a.mp3');

    const json =
        '{"format": "offbeat-playlists", "version": 1, "playlists": ['
        '{"name": "Chill", "songs": [{"file": "a.mp3"}, {"file": "b.mp3"}]}]}';
    final transfer = PlaylistTransfer(laptopDb);
    await transfer.importJson(json, songs);
    final again = await transfer.importJson(json, songs);

    expect(again.songs, 0);
    // The playlist was already here both times: not counted as restored.
    expect(again.playlists, 0);
    final all = await playlists.watchAll().first;
    expect(all.map((p) => p.id), [id]);
    final paths = (await playlists.watchSongs(id).first).map((s) => s.path);
    expect(paths, ['/m/a.mp3', '/m/b.mp3']);
  });

  test('a full backup brings everything to a fresh install, once', () async {
    final phoneSongs = SongRepository(phoneDb);
    await phoneSongs.sync(const [
      Song(path: '/storage/Music/a.mp3', title: 'A', artist: 'X'),
      Song(path: '/storage/Music/b.mp3', title: 'B', artist: 'Y'),
    ]);
    await phoneSongs.setFavorite('/storage/Music/a.mp3', true);
    await phoneSongs.addPlay('/storage/Music/a.mp3', at: DateTime(2026, 11, 1));
    await phoneSongs.addPlay('/storage/Music/a.mp3', at: DateTime(2026, 11, 2));
    final settings = SettingsRepository(phoneDb);
    await settings.setHiddenSongs({'/storage/Music/b.mp3'});
    await settings.setRomajiFixes('/storage/Music/a.mp3', {'剣': 'tsurugi'});
    await settings.setThemeMode('light');
    await settings.setMusicFolders(['/storage/Music']);

    final json = await PlaylistTransfer(phoneDb).exportJson(everything: true);

    // Fresh install: same songs, other folder.
    const songs = [
      Song(path: '/new/a.mp3', title: 'A', artist: 'X'),
      Song(path: '/new/b.mp3', title: 'B', artist: 'Y'),
    ];
    final laptopSongs = SongRepository(laptopDb);
    await laptopSongs.sync(songs);
    final transfer = PlaylistTransfer(laptopDb);
    final result = await transfer.importJson(json, songs);

    expect((result.favorites, result.plays), (1, 2));
    expect(result.hidden, ['/new/b.mp3']);
    expect(result.settings, isTrue);
    final a = (await laptopSongs.getAll()).firstWhere((s) => s.title == 'A');
    expect((a.isFavorite, a.playCount), (true, 2));
    final laptop = SettingsRepository(laptopDb);
    expect(await laptop.getRomajiFixes('/new/a.mp3'), {'剣': 'tsurugi'});
    expect(await laptop.getThemeMode(), 'light');
    // This device's folders aren't overwritten by the phone's.
    expect(await laptop.getMusicFolders(), isEmpty);

    final again = await transfer.importJson(json, songs);
    expect((again.favorites, again.plays), (0, 0));
    final after = (await laptopSongs.getAll()).firstWhere(
      (s) => s.title == 'A',
    );
    expect(after.playCount, 2);
  });

  test('Japanese readings travel, so romaji reads the same', () async {
    await SettingsRepository(phoneDb).putReadings({
      '剣を握る': ['剣', 'ツルギ', 'を', 'オ', '握る', 'ニギル'],
    });

    final json = await PlaylistTransfer(phoneDb)
        .exportJson(everything: true, settings: false);
    await PlaylistTransfer(laptopDb).importJson(json, const []);

    expect(await SettingsRepository(laptopDb).getReadings(['剣を握る', 'x']), {
      '剣を握る': ['剣', 'ツルギ', 'を', 'オ', '握る', 'ニギル'],
    });
  });

  test(
    "a song's speed and pitch travel, but what was set here stays",
    () async {
      const phoneSongs = [
        Song(path: '/storage/Music/a.mp3', title: 'A', artist: 'X'),
        Song(path: '/storage/Music/b.mp3', title: 'B', artist: 'Y'),
      ];
      const laptopSongs = [
        Song(path: r'C:\Music\a.mp3', title: 'A', artist: 'X'),
        Song(path: r'C:\Music\b.mp3', title: 'B', artist: 'Y'),
      ];
      await SongRepository(phoneDb).sync(phoneSongs);
      await SongRepository(laptopDb).sync(laptopSongs);
      final phone = SettingsRepository(phoneDb);
      final laptop = SettingsRepository(laptopDb);
      await phone.setSongSound('/storage/Music/a.mp3', (
        speed: 1.25,
        pitch: 2,
        formant: 0,
        natural: true,
      ));
      await phone.setSongSound('/storage/Music/b.mp3', (
        speed: 1,
        pitch: -1,
        formant: 0,
        natural: true,
      ));
      await laptop.setSongSound(r'C:\Music\b.mp3', (
        speed: 0.8,
        pitch: 3,
        formant: 0,
        natural: true,
      ));

      final json = await PlaylistTransfer(phoneDb)
          .exportJson(everything: true, settings: false);
      await PlaylistTransfer(laptopDb).importJson(json, laptopSongs);

      expect(await laptop.getSongSound(r'C:\Music\a.mp3'), (
        speed: 1.25,
        pitch: 2.0,
        formant: 0.0,
        natural: true,
      ));
      expect(await laptop.getSongSound(r'C:\Music\b.mp3'), (
        speed: 0.8,
        pitch: 3.0,
        formant: 0.0,
        natural: true,
      ));
    },
  );

  test('a sync leaves settings on each device', () async {
    await SettingsRepository(phoneDb).setThemeMode('light');

    final json = await PlaylistTransfer(phoneDb)
        .exportJson(everything: true, settings: false);
    final result = await PlaylistTransfer(laptopDb).importJson(json, const []);

    expect(result.settings, isFalse);
    expect(await SettingsRepository(laptopDb).getThemeMode(), 'dark');
  });

  test('synced data never changes settings, whatever it holds', () async {
    // As if the other side had sent settings anyway.
    const json =
        '{"format":"offbeat-playlists","version":2,'
        '"settings":{"themeMode":"light"}}';
    final result = await PlaylistTransfer(laptopDb)
        .importJson(json, const [], settings: false);

    expect(result.settings, isFalse);
    expect(await SettingsRepository(laptopDb).getThemeMode(), 'dark');
  });

  test("a backup's background photo stays on its own device", () async {
    // The photo's path only means something where it was taken.
    await SettingsRepository(
      phoneDb,
    ).setBackdrop('{"kind":"photo","photo":"/data/backdrop/backdrop-1.jpg"}');

    final json = await PlaylistTransfer(phoneDb).exportJson(everything: true);
    await PlaylistTransfer(laptopDb).importJson(json, const []);

    expect(await SettingsRepository(laptopDb).getBackdrop(), isNull);
  });

  test("a backup's settings don't move the download folder", () async {
    await SettingsRepository(phoneDb).setDownloadFolder(r'D:\Musik');

    final json = await PlaylistTransfer(phoneDb).exportJson(everything: true);
    await PlaylistTransfer(laptopDb).importJson(json, const []);

    expect(await SettingsRepository(laptopDb).getDownloadFolder(), isNull);
  });

  test('rejects files that are not OffBeat exports', () async {
    final transfer = PlaylistTransfer(laptopDb);

    expect(
      () => transfer.importJson('not json', const []),
      throwsFormatException,
    );
    expect(
      () => transfer.importJson('{"playlists": []}', const []),
      throwsFormatException,
    );
  });
}

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/models/song.dart';
import 'package:offbeat/services/playlist_transfer.dart';
import 'package:offbeat/services/storage/database.dart';
import 'package:offbeat/services/storage/playlist_repository.dart';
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

    final json = await PlaylistTransfer(phonePlaylists).exportJson();

    // Laptop: a.mp3 has the same name, b was renamed (same tags), c is missing.
    const laptopSongs = [
      Song(path: r'C:\Music\a.mp3', title: 'A', artist: 'X'),
      Song(path: r'C:\Music\renamed.mp3', title: 'b', artist: 'y'),
    ];
    await SongRepository(laptopDb).sync(laptopSongs);
    final laptopPlaylists = PlaylistRepository(laptopDb);

    final result = await PlaylistTransfer(laptopPlaylists)
        .importJson(json, laptopSongs);

    expect(result, (playlists: 1, songs: 2, missing: 1));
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
    final transfer = PlaylistTransfer(playlists);
    await transfer.importJson(json, songs);
    final again = await transfer.importJson(json, songs);

    expect(again.songs, 0);
    final all = await playlists.watchAll().first;
    expect(all.map((p) => p.id), [id]);
    final paths = (await playlists.watchSongs(id).first).map((s) => s.path);
    expect(paths, ['/m/a.mp3', '/m/b.mp3']);
  });

  test('rejects files that are not OffBeat exports', () async {
    final transfer = PlaylistTransfer(PlaylistRepository(laptopDb));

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

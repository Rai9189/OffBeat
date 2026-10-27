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

      expect(result, (added: 2, removed: 0));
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

      expect(result, (added: 0, removed: 1));
      expect((await songs.getAll()).map((s) => s.title), ['b']);
      expect(await playlists.watchSongs(id).first, isEmpty);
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

    test('lists empty playlists with a count of zero', () async {
      await playlists.create('Empty');

      expect((await playlists.watchAll().first).single.songCount, 0);
    });
  });

  group('SettingsRepository', () {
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
      await settings.setPitch(-2);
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
      expect(await settings.getPitch(), -2);
      expect(await settings.getFade(), const Duration(seconds: 3));
    });
  });
}

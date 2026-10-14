import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/services/storage/database.dart';

void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
  });

  tearDown(() => db.close());

  Future<void> addSong(String path) => db
      .into(db.songs)
      .insert(
        SongsCompanion.insert(
          path: path,
          title: path,
          artist: 'Artist',
          addedAt: DateTime(2026),
        ),
      );

  test('deleting a song removes it from playlists', () async {
    await addSong('/a.mp3');
    final playlistId = await db
        .into(db.playlists)
        .insert(
          PlaylistsCompanion.insert(name: 'Mix', createdAt: DateTime(2026)),
        );
    await db
        .into(db.playlistSongs)
        .insert(
          PlaylistSongsCompanion.insert(
            playlistId: playlistId,
            songPath: '/a.mp3',
            position: 0,
          ),
        );

    await (db.delete(db.songs)..where((s) => s.path.equals('/a.mp3'))).go();

    expect(await db.select(db.playlistSongs).get(), isEmpty);
  });

  test('deleting a playlist removes its entries', () async {
    await addSong('/a.mp3');
    final playlistId = await db
        .into(db.playlists)
        .insert(
          PlaylistsCompanion.insert(name: 'Mix', createdAt: DateTime(2026)),
        );
    await db
        .into(db.playlistSongs)
        .insert(
          PlaylistSongsCompanion.insert(
            playlistId: playlistId,
            songPath: '/a.mp3',
            position: 0,
          ),
        );

    await (db.delete(db.playlists)..where((p) => p.id.equals(playlistId))).go();

    expect(await db.select(db.playlistSongs).get(), isEmpty);
    expect(await db.select(db.songs).get(), hasLength(1));
  });
}

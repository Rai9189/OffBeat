import 'package:drift/drift.dart';

import '../../models/playlist.dart';
import '../../models/song.dart';
import 'database.dart';
import 'song_repository.dart';

/// Creates, edits and reads playlists.
class PlaylistRepository {
  PlaylistRepository(this._db);

  final AppDatabase _db;

  /// All playlists with their song count and cover, newest first.
  Stream<List<Playlist>> watchAll() {
    final count = _db.playlistSongs.songPath.count();
    // The cover of the first song in the playlist that has one.
    final entry = _db.alias(_db.playlistSongs, 'cover_entry');
    final cover = subqueryExpression<String>(
      _db.selectOnly(entry).join([
          innerJoin(
            _db.songs,
            _db.songs.path.equalsExp(entry.songPath),
            useColumns: false,
          ),
        ])
        ..addColumns([_db.songs.coverPath])
        ..where(
          entry.playlistId.equalsExp(_db.playlists.id) &
              _db.songs.coverPath.isNotNull(),
        )
        ..orderBy([OrderingTerm.asc(entry.position)])
        ..limit(1),
    );
    final query =
        _db.select(_db.playlists).join([
            leftOuterJoin(
              _db.playlistSongs,
              _db.playlistSongs.playlistId.equalsExp(_db.playlists.id),
              useColumns: false,
            ),
          ])
          ..addColumns([count, cover])
          ..groupBy([_db.playlists.id])
          ..orderBy([OrderingTerm.desc(_db.playlists.createdAt)]);

    return query.watch().map(
      (rows) => [
        for (final row in rows)
          _toPlaylist(
            row.readTable(_db.playlists),
            row.read(count) ?? 0,
            row.read(cover),
          ),
      ],
    );
  }

  /// One playlist, or null once it has been deleted.
  Stream<Playlist?> watch(int id) =>
      watchAll().map((all) => all.where((p) => p.id == id).firstOrNull);

  /// Songs of a playlist in playlist order.
  Stream<List<Song>> watchSongs(int playlistId) {
    final query =
        _db.select(_db.playlistSongs).join([
            innerJoin(
              _db.songs,
              _db.songs.path.equalsExp(_db.playlistSongs.songPath),
            ),
          ])
          ..where(_db.playlistSongs.playlistId.equals(playlistId))
          ..orderBy([OrderingTerm.asc(_db.playlistSongs.position)]);

    return query.watch().map(
      (rows) => [
        for (final row in rows) SongRepository.toSong(row.readTable(_db.songs)),
      ],
    );
  }

  Future<int> create(String name, {DateTime? now}) {
    return _db
        .into(_db.playlists)
        .insert(
          PlaylistsCompanion.insert(
            name: name.trim(),
            createdAt: now ?? DateTime.now(),
          ),
        );
  }

  Future<void> rename(int id, String name) {
    return (_db.update(_db.playlists)..where((p) => p.id.equals(id))).write(
      PlaylistsCompanion(name: Value(name.trim())),
    );
  }

  /// Sets the playlist's own cover; null goes back to the first song's.
  Future<void> setCover(int id, String? path) {
    return (_db.update(_db.playlists)..where((p) => p.id.equals(id))).write(
      PlaylistsCompanion(cover: Value(path)),
    );
  }

  Future<void> delete(int id) {
    return (_db.delete(_db.playlists)..where((p) => p.id.equals(id))).go();
  }

  /// Adds [songPath] at the end. Returns false if it was already there.
  Future<bool> addSong(int playlistId, String songPath) {
    return _db.transaction(() async {
      final existing =
          await (_db.select(_db.playlistSongs)..where(
                (e) =>
                    e.playlistId.equals(playlistId) &
                    e.songPath.equals(songPath),
              ))
              .getSingleOrNull();
      if (existing != null) return false;

      final max = _db.playlistSongs.position.max();
      final last =
          await (_db.selectOnly(_db.playlistSongs)
                ..addColumns([max])
                ..where(_db.playlistSongs.playlistId.equals(playlistId)))
              .map((row) => row.read(max))
              .getSingle();

      await _db
          .into(_db.playlistSongs)
          .insert(
            PlaylistSongsCompanion.insert(
              playlistId: playlistId,
              songPath: songPath,
              position: (last ?? -1) + 1,
            ),
          );
      return true;
    });
  }

  Future<void> removeSong(int playlistId, String songPath) {
    return (_db.delete(_db.playlistSongs)..where(
          (e) => e.playlistId.equals(playlistId) & e.songPath.equals(songPath),
        ))
        .go();
  }

  /// Saves a new order, e.g. after the user dragged a song.
  Future<void> reorder(int playlistId, List<String> orderedPaths) async {
    // Songs not in [orderedPaths] (e.g. hidden ones) keep
    // their order, after the others, so no two songs share a place.
    final rest = [
      for (final row
          in await (_db.select(_db.playlistSongs)
                ..where((e) => e.playlistId.equals(playlistId))
                ..orderBy([(e) => OrderingTerm(expression: e.position)]))
              .get())
        if (!orderedPaths.contains(row.songPath)) row.songPath,
    ];
    final all = [...orderedPaths, ...rest];
    await _db.batch((batch) {
      for (var i = 0; i < all.length; i++) {
        batch.update(
          _db.playlistSongs,
          PlaylistSongsCompanion(position: Value(i)),
          where: (e) =>
              e.playlistId.equals(playlistId) & e.songPath.equals(all[i]),
        );
      }
    });
  }

  static Playlist _toPlaylist(
    PlaylistRow row,
    int songCount,
    String? firstCover,
  ) => Playlist(
    id: row.id,
    name: row.name,
    createdAt: row.createdAt,
    songCount: songCount,
    coverPath: row.cover ?? firstCover,
    ownCover: row.cover != null,
  );
}

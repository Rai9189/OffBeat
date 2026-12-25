import 'dart:convert';

import 'package:drift/drift.dart';

import '../../models/song.dart';
import 'database.dart';
import 'song_repository.dart';

/// A deleted song that can still come back. [song] is as it was, with its
/// old path; [hidden] whether it was hidden from the library.
typedef TrashedSong = ({int id, Song song, DateTime deletedAt, bool hidden});

/// Keeps what the library knew about deleted songs: tags, favorite,
/// playlists and plays.
class TrashRepository {
  TrashRepository(this._db);

  final AppDatabase _db;

  /// The Trash, last deleted first.
  Stream<List<TrashedSong>> watchAll() =>
      (_db.select(_db.trashedSongs)..orderBy([
            (t) => OrderingTerm.desc(t.deletedAt),
            (t) => OrderingTerm.desc(t.id),
          ]))
          .watch()
          .map((rows) => rows.map(_toTrashed).toList());

  Future<List<TrashedSong>> getAll() => watchAll().first;

  static TrashedSong _toTrashed(TrashRow row) {
    final data = jsonDecode(row.data) as Map<String, dynamic>;
    return (
      id: row.id,
      song: SongRepository.toSong(
        SongRow.fromJson(data['song'] as Map<String, dynamic>),
      ),
      deletedAt: row.deletedAt,
      hidden: data['hidden'] == true,
    );
  }

  /// Notes the song at [path] in the Trash; it stays in the library until
  /// [finish], so its file can be moved in between. Null when the library
  /// doesn't have it.
  Future<int?> add(String path, {bool hidden = false, DateTime? now}) =>
      _db.transaction(() async {
        final song = await (_db.select(
          _db.songs,
        )..where((s) => s.path.equals(path))).getSingleOrNull();
        if (song == null) return null;
        final places = await (_db.select(
          _db.playlistSongs,
        )..where((e) => e.songPath.equals(path))).get();
        final plays = await (_db.select(
          _db.plays,
        )..where((e) => e.songPath.equals(path))).get();
        return _db
            .into(_db.trashedSongs)
            .insert(
              TrashedSongsCompanion.insert(
                path: path,
                deletedAt: now ?? DateTime.now(),
                data: jsonEncode({
                  'song': song.toJson(),
                  'hidden': hidden,
                  'playlists': [
                    for (final e in places) [e.playlistId, e.position],
                  ],
                  'plays': [
                    for (final e in plays) e.playedAt.millisecondsSinceEpoch,
                  ],
                }),
              ),
            );
      });

  /// Puts the song of row [id] back in the library at [path], with its
  /// favorite, its plays and its place in the playlists that still exist.
  Future<void> restore(int id, String path) => _db.transaction(() async {
    final row = await (_db.select(
      _db.trashedSongs,
    )..where((t) => t.id.equals(id))).getSingle();
    final data = jsonDecode(row.data) as Map<String, dynamic>;
    final song = SongRow.fromJson(data['song'] as Map<String, dynamic>);
    // A rescan may have found the file already.
    await _db.into(_db.songs).insertOnConflictUpdate(song.copyWith(path: path));

    final playlists = {
      for (final list in await _db.select(_db.playlists).get()) list.id,
    };
    for (final [playlist as int, position as int] in data['playlists']) {
      if (!playlists.contains(playlist)) continue;
      // Makes room when others moved up into its place.
      final taken =
          await (_db.select(_db.playlistSongs)..where(
                (e) =>
                    e.playlistId.equals(playlist) & e.position.equals(position),
              ))
              .get();
      if (taken.isNotEmpty) {
        await _db.customUpdate(
          'UPDATE playlist_songs SET position = position + 1 '
          'WHERE playlist_id = ? AND position >= ?',
          variables: [Variable.withInt(playlist), Variable.withInt(position)],
          updates: {_db.playlistSongs},
        );
      }
      await _db
          .into(_db.playlistSongs)
          .insert(
            PlaylistSongsCompanion.insert(
              playlistId: playlist,
              songPath: path,
              position: position,
            ),
            mode: InsertMode.insertOrIgnore,
          );
    }
    await _db.batch((batch) {
      for (final at in (data['plays'] as List).cast<int>()) {
        batch.insert(
          _db.plays,
          PlaysCompanion.insert(
            songPath: path,
            playedAt: DateTime.fromMillisecondsSinceEpoch(at),
          ),
        );
      }
    });
    await remove(id);
  });

  /// Forgets row [id].
  Future<void> remove(int id) =>
      (_db.delete(_db.trashedSongs)..where((t) => t.id.equals(id))).go();
}

import 'package:drift/drift.dart';

import '../../models/song.dart';
import 'database.dart';

/// Result of saving a fresh scan into the database.
typedef SyncResult = ({int added, int removed});

/// Reads and writes the song library.
class SongRepository {
  SongRepository(this._db);

  final AppDatabase _db;

  /// All songs, sorted by title. Emits again whenever the library changes.
  Stream<List<Song>> watchAll() {
    final query = _db.select(_db.songs)
      ..orderBy([
        (s) => OrderingTerm(expression: s.title.collate(Collate.noCase)),
      ]);
    return query.watch().map((rows) => rows.map(toSong).toList());
  }

  Future<List<Song>> getAll() => watchAll().first;

  /// Saves the result of a scan:
  /// - new files are added (with today as "added" date),
  /// - known files get fresh tags but keep their favorite flag and date,
  /// - files that are gone are deleted (and drop out of every playlist).
  Future<SyncResult> sync(List<Song> scanned, {DateTime? now}) {
    final addedAt = now ?? DateTime.now();
    return _db.transaction(() async {
      final existing = (await _db.select(_db.songs).get())
          .map((row) => row.path)
          .toSet();
      final scannedPaths = scanned.map((s) => s.path).toSet();

      await _db.batch((batch) {
        for (final song in scanned) {
          batch.insert(
            _db.songs,
            SongsCompanion.insert(
              path: song.path,
              title: song.title,
              version: Value(song.version),
              artist: song.artist,
              album: Value(song.album),
              durationMs: Value(song.duration?.inMilliseconds),
              coverPath: Value(song.coverPath),
              addedAt: addedAt,
              year: Value(song.year),
              sizeBytes: Value(song.size),
            ),
            onConflict: DoUpdate(
              (_) => SongsCompanion(
                title: Value(song.title),
                version: Value(song.version),
                artist: Value(song.artist),
                album: Value(song.album),
                durationMs: Value(song.duration?.inMilliseconds),
                coverPath: Value(song.coverPath),
                year: Value(song.year),
                sizeBytes: Value(song.size),
              ),
            ),
          );
        }
      });

      final missing = existing.difference(scannedPaths).toList();
      // Delete in chunks to stay below SQLite's limit on query variables.
      for (var i = 0; i < missing.length; i += 500) {
        final chunk = missing.sublist(i, (i + 500).clamp(0, missing.length));
        await (_db.delete(_db.songs)..where((s) => s.path.isIn(chunk))).go();
      }

      return (
        added: scannedPaths.difference(existing).length,
        removed: missing.length,
      );
    });
  }

  /// Saves fresh tags of one song (after editing it), keeping its favorite
  /// flag and "added" date. [oldPath] is its path before a rename; the song
  /// keeps its place in every playlist.
  Future<void> update(Song song, {String? oldPath}) {
    final tags = SongsCompanion(
      title: Value(song.title),
      version: Value(song.version),
      artist: Value(song.artist),
      album: Value(song.album),
      durationMs: Value(song.duration?.inMilliseconds),
      coverPath: Value(song.coverPath),
      year: Value(song.year),
      sizeBytes: Value(song.size),
    );
    if (oldPath == null || oldPath == song.path) {
      return (_db.update(
        _db.songs,
      )..where((s) => s.path.equals(song.path))).write(tags);
    }
    return _db.transaction(() async {
      final old = await (_db.select(
        _db.songs,
      )..where((s) => s.path.equals(oldPath))).getSingle();
      await _db
          .into(_db.songs)
          .insert(
            tags.copyWith(
              path: Value(song.path),
              addedAt: Value(old.addedAt),
              isFavorite: Value(old.isFavorite),
              playCount: Value(old.playCount),
            ),
          );
      await (_db.update(_db.playlistSongs)
            ..where((ps) => ps.songPath.equals(oldPath)))
          .write(PlaylistSongsCompanion(songPath: Value(song.path)));
      await (_db.delete(_db.songs)..where((s) => s.path.equals(oldPath))).go();
    });
  }

  /// Counts one more play of the song at [path].
  Future<void> addPlay(String path) => _db.customUpdate(
    'UPDATE songs SET play_count = play_count + 1 WHERE path = ?',
    variables: [Variable.withString(path)],
    updates: {_db.songs},
  );

  /// Removes songs whose files were deleted (they drop out of playlists).
  Future<void> delete(Iterable<String> paths) =>
      (_db.delete(_db.songs)..where((s) => s.path.isIn(paths))).go();

  Future<void> setFavorite(String path, bool isFavorite) {
    return (_db.update(_db.songs)..where((s) => s.path.equals(path))).write(
      SongsCompanion(isFavorite: Value(isFavorite)),
    );
  }

  static Song toSong(SongRow row) => Song(
    path: row.path,
    title: row.title,
    version: row.version,
    artist: row.artist,
    album: row.album,
    duration: row.durationMs == null
        ? null
        : Duration(milliseconds: row.durationMs!),
    coverPath: row.coverPath,
    addedAt: row.addedAt,
    isFavorite: row.isFavorite,
    year: row.year,
    size: row.sizeBytes,
    playCount: row.playCount,
  );
}

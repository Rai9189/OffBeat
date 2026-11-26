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
      // Saved YouTube songs have no file to find, so a scan leaves them be.
      final existing = (await _db.select(_db.songs).get())
          .map((row) => row.path)
          .where((path) => !path.startsWith(Song.youtubePrefix))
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
      await (_db.update(_db.plays)..where((p) => p.songPath.equals(oldPath)))
          .write(PlaysCompanion(songPath: Value(song.path)));
      await (_db.delete(_db.songs)..where((s) => s.path.equals(oldPath))).go();
    });
  }

  /// Keeps a YouTube song in the library (needed before it can be a
  /// favorite or go in a playlist). Does nothing if it's already there.
  Future<void> saveOnline(Song song) => _db
      .into(_db.songs)
      .insert(
        SongsCompanion.insert(
          path: song.path,
          title: song.title,
          artist: song.artist,
          durationMs: Value(song.duration?.inMilliseconds),
          coverPath: Value(song.coverPath),
          addedAt: DateTime.now(),
        ),
        mode: InsertMode.insertOrIgnore,
      );

  /// Counts one more play of the song at [path], and notes when. YouTube
  /// songs only count once they're saved in the library.
  Future<void> addPlay(String path, {DateTime? at}) =>
      _db.transaction(() async {
        final saved = await (_db.select(
          _db.songs,
        )..where((s) => s.path.equals(path))).getSingleOrNull();
        if (saved == null) return;
        await _db.customUpdate(
          'UPDATE songs SET play_count = play_count + 1 WHERE path = ?',
          variables: [Variable.withString(path)],
          updates: {_db.songs},
        );
        await _db
            .into(_db.plays)
            .insert(
              PlaysCompanion.insert(
                songPath: path,
                playedAt: at ?? DateTime.now(),
              ),
            );
      });

  /// How often each song was played from [from] up to [to], most first.
  Stream<List<({String path, int plays})>> watchPlaysBetween(
    DateTime from,
    DateTime to,
  ) {
    final plays = _db.plays.id.count();
    final query = _db.selectOnly(_db.plays)
      ..addColumns([_db.plays.songPath, plays])
      ..where(_db.plays.playedAt.isBetweenValues(from, to))
      ..groupBy([_db.plays.songPath])
      ..orderBy([OrderingTerm.desc(plays)]);
    return query.watch().map(
      (rows) => [
        for (final row in rows)
          (path: row.read(_db.plays.songPath)!, plays: row.read(plays)!),
      ],
    );
  }

  /// When each play from [from] up to [to] happened, for Replay's clock.
  Stream<List<DateTime>> watchPlayTimesBetween(DateTime from, DateTime to) =>
      (_db.select(_db.plays)
            ..where((p) => p.playedAt.isBetweenValues(from, to)))
          .watch()
          .map((rows) => [for (final row in rows) row.playedAt]);

  /// Each song's first play ever, for Replay's "new to you".
  Stream<Map<String, DateTime>> watchFirstPlays() {
    final first = _db.plays.playedAt.min();
    final query = _db.selectOnly(_db.plays)
      ..addColumns([_db.plays.songPath, first])
      ..groupBy([_db.plays.songPath]);
    return query.watch().map(
      (rows) => {
        for (final row in rows) row.read(_db.plays.songPath)!: row.read(first)!,
      },
    );
  }

  /// Paths of the songs played last, most recent first, each once.
  Stream<List<String>> watchRecentlyPlayed({int limit = 30}) {
    final last = _db.plays.playedAt.max();
    final query = _db.selectOnly(_db.plays)
      ..addColumns([_db.plays.songPath, last])
      ..groupBy([_db.plays.songPath])
      ..orderBy([OrderingTerm.desc(last)])
      ..limit(limit);
    return query.watch().map(
      (rows) => [for (final row in rows) row.read(_db.plays.songPath)!],
    );
  }

  /// Removes songs whose files were deleted (they drop out of playlists).
  Future<void> delete(Iterable<String> paths) =>
      (_db.delete(_db.songs)..where((s) => s.path.isIn(paths))).go();

  Future<void> setFavorite(String path, bool isFavorite) {
    return (_db.update(_db.songs)..where((s) => s.path.equals(path))).write(
      SongsCompanion(isFavorite: Value(isFavorite)),
    );
  }

  static Song toSong(SongRow row) {
    // "ONE OK ROCK - The Beginning" with no artist tag: show the artist
    // from the name. The file itself is left as it is.
    final split = row.artist == Song.unknownArtist
        ? Song.splitTitle(row.title)
        : null;
    final artist = Song.tidyName(split?.artist ?? row.artist);
    var title = split?.title ?? row.title;
    // "adore - did i tell u" by adore: the artist is shown anyway.
    if (title.toLowerCase().startsWith('${artist.toLowerCase()} - ')) {
      title = title.substring(artist.length + 3).trim();
    }
    return Song(
      path: row.path,
      title: title.isEmpty ? row.title : title,
      version: row.version,
      artist: artist,
      album: row.album == null ? null : Song.tidyName(row.album!),
      duration: row.durationMs == null
          ? null
          : Duration(milliseconds: row.durationMs!),
      coverPath: row.coverPath,
      addedAt: row.addedAt,
      isFavorite: row.isFavorite,
      // Some taggers write 0 for "no year".
      year: (row.year ?? 0) > 0 ? row.year : null,
      size: row.sizeBytes,
      playCount: row.playCount,
    );
  }
}

import 'package:drift/drift.dart';

import '../../models/song.dart';
import 'database.dart';

/// Result of saving a fresh scan into the database. [moved] holds the
/// songs renamed or moved outside OffBeat, as (old path, new path).
typedef SyncResult = ({int added, int removed, List<(String, String)> moved});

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
  /// - a gone file with the same size and length as one new file was
  ///   renamed or moved: it keeps its favorite, playlists and plays,
  /// - files that are gone are deleted (and drop out of every playlist).
  Future<SyncResult> sync(List<Song> scanned, {DateTime? now}) {
    final addedAt = now ?? DateTime.now();
    return _db.transaction(() async {
      final rows = await _db.select(_db.songs).get();
      final existing = rows.map((row) => row.path).toSet();
      final scannedPaths = scanned.map((s) => s.path).toSet();

      final moved = _findMoves(
        gone: rows.where((row) => !scannedPaths.contains(row.path)),
        fresh: scanned.where((song) => !existing.contains(song.path)),
      );
      for (final (from, to) in moved) {
        await _move(from, to);
        existing
          ..remove(from)
          ..add(to);
      }

      await _db.batch((batch) {
        for (final song in scanned) {
          batch.insert(
            _db.songs,
            SongsCompanion.insert(
              path: song.path,
              title: song.title,
              version: Value(song.version),
              featuring: Value(song.featuring),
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
                featuring: Value(song.featuring),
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
        moved: moved,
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
      featuring: Value(song.featuring),
      artist: Value(song.artist),
      album: Value(song.album),
      durationMs: Value(song.duration?.inMilliseconds),
      coverPath: Value(song.coverPath),
      year: Value(song.year),
      sizeBytes: Value(song.size),
    );
    return _db.transaction(() async {
      if (oldPath != null && oldPath != song.path) {
        await _move(oldPath, song.path);
      }
      await (_db.update(
        _db.songs,
      )..where((s) => s.path.equals(song.path))).write(tags);
    });
  }

  /// Pairs gone songs with new files by size and length, keeping only
  /// pairs where neither side has a look-alike.
  // ponytail: a file renamed and re-tagged elsewhere changes size, so it
  // comes back as a new song; match on audio content if that bites.
  static List<(String, String)> _findMoves({
    required Iterable<SongRow> gone,
    required Iterable<Song> fresh,
  }) {
    String? key(int? size, int? durationMs) =>
        size == null ? null : '$size/$durationMs';
    final goneByKey = <String, List<String>>{};
    for (final row in gone) {
      final k = key(row.sizeBytes, row.durationMs);
      if (k != null) (goneByKey[k] ??= []).add(row.path);
    }
    final freshByKey = <String, List<String>>{};
    for (final song in fresh) {
      final k = key(song.size, song.duration?.inMilliseconds);
      if (k != null) (freshByKey[k] ??= []).add(song.path);
    }
    return [
      for (final MapEntry(key: k, value: from) in goneByKey.entries)
        if (from.length == 1 && freshByKey[k]?.length == 1)
          (from.single, freshByKey[k]!.single),
    ];
  }

  /// Gives the song at [from] the path [to], keeping its favorite flag,
  /// "added" date, plays and place in every playlist.
  Future<void> _move(String from, String to) async {
    final old = await (_db.select(
      _db.songs,
    )..where((s) => s.path.equals(from))).getSingle();
    await _db
        .into(_db.songs)
        .insert(old.toCompanion(false).copyWith(path: Value(to)));
    await (_db.update(_db.playlistSongs)
          ..where((ps) => ps.songPath.equals(from)))
        .write(PlaylistSongsCompanion(songPath: Value(to)));
    await (_db.update(_db.plays)..where((p) => p.songPath.equals(from))).write(
      PlaysCompanion(songPath: Value(to)),
    );
    await (_db.delete(_db.songs)..where((s) => s.path.equals(from))).go();
  }

  /// Counts one more play of the song at [path], and notes when.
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
  Stream<List<({String path, DateTime at})>> watchPlayTimesBetween(
    DateTime from,
    DateTime to,
  ) =>
      (_db.select(
        _db.plays,
      )..where((p) => p.playedAt.isBetweenValues(from, to))).watch().map(
        (rows) => [
          for (final row in rows) (path: row.songPath, at: row.playedAt),
        ],
      );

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
      featuring: row.featuring,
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

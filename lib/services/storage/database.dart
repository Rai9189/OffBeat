import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

part 'database.g.dart';

// After changing a table, regenerate database.g.dart with:
//   dart run build_runner build

/// Every MP3 found by the last scan.
@DataClassName('SongRow')
class Songs extends Table {
  TextColumn get path => text()();
  TextColumn get title => text()();

  /// Which take of the song this is, e.g. "Remix" (the ID3 TIT3 frame).
  TextColumn get version => text().nullable()();

  /// Who sings along with the artist ("ft."), from the file's tags.
  TextColumn get featuring => text().nullable()();
  TextColumn get artist => text()();
  TextColumn get album => text().nullable()();
  IntColumn get durationMs => integer().nullable()();
  TextColumn get coverPath => text().nullable()();
  DateTimeColumn get addedAt => dateTime()();
  BoolColumn get isFavorite => boolean().withDefault(const Constant(false))();
  IntColumn get year => integer().nullable()();
  IntColumn get sizeBytes => integer().nullable()();

  /// Plays of at least 30 seconds (or to the end of shorter songs).
  IntColumn get playCount => integer().withDefault(const Constant(0))();

  @override
  Set<Column<Object>> get primaryKey => {path};
}

@DataClassName('PlaylistRow')
class Playlists extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text()();
  DateTimeColumn get createdAt => dateTime()();

  /// A cover the user chose (a song's, or a picture of their own); null
  /// uses the first song's.
  TextColumn get cover => text().nullable()();
}

/// Which songs are in which playlist, and in what order.
/// Rows disappear automatically when the playlist or the song is deleted.
@DataClassName('PlaylistSongRow')
class PlaylistSongs extends Table {
  IntColumn get playlistId =>
      integer().references(Playlists, #id, onDelete: KeyAction.cascade)();
  TextColumn get songPath =>
      text().references(Songs, #path, onDelete: KeyAction.cascade)();
  IntColumn get position => integer()();

  @override
  Set<Column<Object>> get primaryKey => {playlistId, songPath};
}

/// One row per counted play (see PlayCounter), for "Recently played" and,
/// later, listening stats. Rows go with the song.
@DataClassName('PlayRow')
// "Recently played" looks up each song's last play; Replay a stretch of
// dates. Without these, both read every play ever made.
@TableIndex(name: 'plays_by_song', columns: {#songPath, #playedAt})
@TableIndex(name: 'plays_by_date', columns: {#playedAt, #songPath})
class Plays extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get songPath =>
      text().references(Songs, #path, onDelete: KeyAction.cascade)();
  DateTimeColumn get playedAt => dateTime()();
}

/// Songs deleted in the last weeks, whose files wait in the Trash. Not rows
/// of [Songs], so nothing else in the app sees them.
@DataClassName('TrashRow')
class TrashedSongs extends Table {
  /// Also names the file in the Trash (TrashFiles).
  IntColumn get id => integer().autoIncrement()();

  /// Where the file was.
  TextColumn get path => text()();
  DateTimeColumn get deletedAt => dateTime()();

  /// The song's row, playlists and plays as JSON (TrashRepository).
  TextColumn get data => text()();
}

/// Simple key/value store for settings (folders, last song, theme, ...).
@DataClassName('SettingRow')
class Settings extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column<Object>> get primaryKey => {key};
}

@DriftDatabase(
  tables: [Songs, Playlists, PlaylistSongs, Settings, Plays, TrashedSongs],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor])
    : super(executor ?? driftDatabase(name: 'offbeat'));

  @override
  int get schemaVersion => 8;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        // Filled in by the next scan (year, size) and by playing (count).
        await m.addColumn(songs, songs.year);
        await m.addColumn(songs, songs.sizeBytes);
        await m.addColumn(songs, songs.playCount);
      }
      if (from < 3) {
        await m.addColumn(songs, songs.version);
        // Songs without a size are read again on the next scan, so the
        // versions already in the files show up without a manual rescan.
        await customStatement('UPDATE songs SET size_bytes = NULL');
      }
      if (from < 4) await m.createTable(plays);
      if (from < 5) {
        await m.createIndex(playsBySong);
        await m.createIndex(playsByDate);
      }
      if (from < 6) await m.addColumn(playlists, playlists.cover);
      if (from < 7) {
        await m.addColumn(songs, songs.featuring);
        // Read again on the next scan, as for versions above.
        await customStatement('UPDATE songs SET size_bytes = NULL');
      }
      if (from < 8) await m.createTable(trashedSongs);
    },
    beforeOpen: (details) async {
      // SQLite only enforces "onDelete: cascade" with this switched on.
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );
}

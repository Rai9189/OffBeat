import 'dart:convert';
import 'dart:math';

import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;

import '../models/song.dart';
import 'storage/database.dart';
import 'storage/playlist_repository.dart';
import 'storage/settings_repository.dart';

/// Result of importing a backup or playlist file. [hidden] are the paths of
/// songs to hide; [settings] tells whether settings were restored.
typedef ImportResult = ({
  int playlists,
  int songs,
  int missing,
  int favorites,
  int plays,
  List<String> hidden,
  bool settings,
});

/// Moves playlists, and with [exportJson]'s `everything` also favorites,
/// plays, hidden songs, romaji fixes and settings, between devices
/// (phone ↔ laptop, or a fresh install) as a JSON file.
///
/// Song paths differ per device, so songs are matched by file name first,
/// then by title + artist. Restoring only adds: nothing here is removed,
/// and restoring the same file twice doubles nothing.
class PlaylistTransfer {
  PlaylistTransfer(this._db) : _repo = PlaylistRepository(_db);

  final AppDatabase _db;
  final PlaylistRepository _repo;

  static const format = 'offbeat-playlists';
  static const version = 2;

  /// Settings that belong to this device (folders, where playback stopped,
  /// the online switch) or are kept per song elsewhere in the file.
  static const _deviceSettings = {
    'updateCheck',
    'musicFolders',
    'hiddenFolders',
    'hiddenSongs',
    'lastSongPath',
    'lastPositionMs',
    'online',
    SettingsRepository.downloadFolderKey,
    SettingsRepository.karaokeLimitKey,
    SettingsRepository.syncReadyKey,
    // Holds the path of a photo in this device's app folder.
    'backdrop',
  };
  static const _romajiPrefix = 'romajiFixes:';
  static const _soundPrefix = SettingsRepository.songSoundPrefix;
  static const _readingPrefix = SettingsRepository.readingPrefix;

  /// [settings] false leaves settings out, e.g. for a sync, where each
  /// device keeps its own look and sound.
  Future<String> exportJson({
    bool everything = false,
    bool settings = true,
  }) async {
    final playlists = await _repo.watchAll().first;
    final data = <Map<String, Object?>>[];
    for (final playlist in playlists.reversed) {
      final songs = await _repo.watchSongs(playlist.id).first;
      data.add({
        'name': playlist.name,
        'songs': [
          for (final song in songs)
            {
              'file': p.basename(song.path),
              'title': song.title,
              'artist': song.artist,
            },
        ],
      });
    }
    return const JsonEncoder.withIndent('  ').convert({
      'format': format,
      'version': version,
      'playlists': data,
      if (everything) ...await _exportRest(settings: settings),
    });
  }

  /// Per-song data (favorite, hidden, plays, romaji fixes) and settings.
  Future<Map<String, Object?>> _exportRest({required bool settings}) async {
    final saved = {
      for (final row in await _db.select(_db.settings).get())
        row.key: row.value,
    };
    final hidden = saved['hiddenSongs'] == null
        ? const <String>{}
        : (jsonDecode(saved['hiddenSongs']!) as List).cast<String>().toSet();
    final played = <String, List<int>>{};
    for (final play in await _db.select(_db.plays).get()) {
      (played[play.songPath] ??= []).add(
        play.playedAt.millisecondsSinceEpoch ~/ 1000,
      );
    }

    final songs = <Map<String, Object?>>[];
    for (final row in await _db.select(_db.songs).get()) {
      final romaji = saved['$_romajiPrefix${row.path}'];
      final sound = saved['$_soundPrefix${row.path}'];
      final times = played[row.path];
      if (!row.isFavorite &&
          !hidden.contains(row.path) &&
          row.playCount == 0 &&
          times == null &&
          romaji == null &&
          sound == null) {
        continue;
      }
      songs.add({
        'file': p.basename(row.path),
        'title': row.title,
        'artist': row.artist,
        if (row.isFavorite) 'favorite': true,
        if (hidden.contains(row.path)) 'hidden': true,
        if (row.playCount > 0) 'playCount': row.playCount,
        'played': ?times,
        if (romaji != null) 'romaji': jsonDecode(romaji),
        if (sound != null) 'sound': jsonDecode(sound),
      });
    }
    return {
      'songs': songs,
      // Japanese readings by lyric line, from the phone's dictionary, so the
      // other side's romaji reads the same.
      'readings': {
        for (final MapEntry(:key, :value) in saved.entries)
          if (key.startsWith(_readingPrefix))
            key.substring(_readingPrefix.length): jsonDecode(value),
      },
      if (settings)
        'settings': {
          for (final MapEntry(:key, :value) in saved.entries)
            if (!_deviceSettings.contains(key) &&
                !key.startsWith(_romajiPrefix) &&
                !key.startsWith(_soundPrefix) &&
                !key.startsWith(_readingPrefix))
              key: value,
        },
    };
  }

  /// Creates the playlists from [json], using songs from [library]. A
  /// playlist whose name is already here gets the missing songs added
  /// instead, so importing the same file twice doesn't double anything.
  /// Throws [FormatException] when the file is not an OffBeat export.
  /// [settings] false ignores any settings in it, e.g. for a sync, where
  /// each device keeps its own look and sound whatever the other side sends.
  Future<ImportResult> importJson(
    String json,
    List<Song> library, {
    bool settings = true,
  }) async {
    final Object? decoded;
    try {
      decoded = jsonDecode(json);
    } on FormatException {
      throw const FormatException('This is not an OffBeat playlist file.');
    }
    if (decoded is! Map || decoded['format'] != format) {
      throw const FormatException('This is not an OffBeat playlist file.');
    }

    final find = _matcher(library);
    final existing = <String, int>{
      for (final playlist in await _repo.watchAll().first)
        playlist.name.trim().toLowerCase(): playlist.id,
    };

    var playlistCount = 0;
    var songCount = 0;
    var missing = 0;
    for (final entry in (decoded['playlists'] as List? ?? const [])) {
      if (entry is! Map || entry['name'] is! String) continue;
      final name = entry['name'] as String;
      final key = name.trim().toLowerCase();
      // Counted only when new; one already here just gets missing songs.
      if (!existing.containsKey(key)) playlistCount++;
      final id = existing[key] ??= await _repo.create(name);

      for (final item in (entry['songs'] as List? ?? const [])) {
        if (item is! Map) continue;
        final song = find(item);
        if (song == null) {
          missing++;
        } else if (await _repo.addSong(id, song.path)) {
          songCount++;
        }
      }
    }

    final rest = await _importRest(decoded, find, settings: settings);
    return (
      playlists: playlistCount,
      songs: songCount,
      missing: missing + rest.missing,
      favorites: rest.favorites,
      plays: rest.plays,
      hidden: rest.hidden,
      settings: rest.settings,
    );
  }

  /// Restores what a full backup holds besides playlists.
  Future<
    ({
      int missing,
      int favorites,
      int plays,
      List<String> hidden,
      bool settings,
    })
  >
  _importRest(
    Map<dynamic, dynamic> decoded,
    Song? Function(Map) find, {
    required bool settings,
  }) {
    return _db.transaction(() async {
      var missing = 0;
      var favorites = 0;
      var plays = 0;
      final hidden = <String>[];

      for (final item in (decoded['songs'] as List? ?? const [])) {
        if (item is! Map) continue;
        final song = find(item);
        if (song == null) {
          missing++;
          continue;
        }
        if (item['favorite'] == true) {
          // Counted only when it wasn't a favorite here already.
          favorites +=
              await (_db.update(_db.songs)..where(
                    (s) => s.path.equals(song.path) & s.isFavorite.not(),
                  ))
                  .write(const SongsCompanion(isFavorite: Value(true)));
        }
        if (item['hidden'] == true) hidden.add(song.path);
        if (item['romaji'] case final Map fixes) {
          final key = '$_romajiPrefix${song.path}';
          final row = await (_db.select(
            _db.settings,
          )..where((s) => s.key.equals(key))).getSingleOrNull();
          final here = row == null ? const {} : jsonDecode(row.value) as Map;
          await _db
              .into(_db.settings)
              .insertOnConflictUpdate(
                SettingsCompanion.insert(
                  key: key,
                  value: jsonEncode({...fixes, ...here}),
                ),
              );
        }
        // Only where this side has none: what was set here stays.
        if (item['sound'] case {'speed': num speed, 'pitch': num pitch}) {
          await _db
              .into(_db.settings)
              .insert(
                SettingsCompanion.insert(
                  key: '$_soundPrefix${song.path}',
                  value: jsonEncode({'speed': speed, 'pitch': pitch}),
                ),
                mode: InsertMode.insertOrIgnore,
              );
        }
        plays += await _addPlays(song.path, [
          for (final t in item['played'] as List? ?? const []) t as int,
        ], item['playCount'] as int? ?? 0);
      }

      if (decoded['readings'] case final Map readings) {
        await SettingsRepository(_db).putReadings({
          for (final MapEntry(:key, :value) in readings.entries)
            if (key is String && value is List) key: value.cast<String>(),
        });
      }

      final saved = settings ? decoded['settings'] : null;
      if (saved is Map) {
        for (final MapEntry(:key, :value) in saved.entries) {
          if (key is! String || value is! String) continue;
          if (_deviceSettings.contains(key) ||
              key.startsWith(_romajiPrefix) ||
              key.startsWith(_soundPrefix) ||
              key.startsWith(_readingPrefix)) {
            continue;
          }
          await _db
              .into(_db.settings)
              .insertOnConflictUpdate(
                SettingsCompanion.insert(key: key, value: value),
              );
        }
      }
      return (
        missing: missing,
        favorites: favorites,
        plays: plays,
        hidden: hidden,
        settings: saved is Map && saved.isNotEmpty,
      );
    });
  }

  /// Adds the plays at [seconds] that aren't here yet, and raises the play
  /// count by as many (or to [count], counts from before plays had dates).
  Future<int> _addPlays(String path, List<int> seconds, int count) async {
    final known = {
      for (final play in await (_db.select(
        _db.plays,
      )..where((p) => p.songPath.equals(path))).get())
        play.playedAt.millisecondsSinceEpoch ~/ 1000,
    };
    final fresh = seconds.toSet().difference(known);
    await _db.batch((batch) {
      batch.insertAll(_db.plays, [
        for (final t in fresh)
          PlaysCompanion.insert(
            songPath: path,
            playedAt: DateTime.fromMillisecondsSinceEpoch(t * 1000),
          ),
      ]);
    });
    final row = await (_db.select(
      _db.songs,
    )..where((s) => s.path.equals(path))).getSingle();
    final total = max(row.playCount + fresh.length, count);
    if (total != row.playCount) {
      await (_db.update(_db.songs)..where((s) => s.path.equals(path))).write(
        SongsCompanion(playCount: Value(total)),
      );
    }
    return fresh.length;
  }

  /// Finds a song of [library] by the file name in an entry, else by its
  /// title + artist.
  static Song? Function(Map) _matcher(List<Song> library) {
    final byFile = <String, Song>{
      for (final song in library) p.basename(song.path).toLowerCase(): song,
    };
    final byTags = <String, Song>{
      for (final song in library) _tagKey(song.title, song.artist): song,
    };
    return (item) =>
        byFile[(item['file'] as String?)?.toLowerCase()] ??
        byTags[_tagKey(
          item['title'] as String? ?? '',
          item['artist'] as String? ?? '',
        )];
  }

  static String _tagKey(String title, String artist) =>
      '${title.trim().toLowerCase()}\u0000${artist.trim().toLowerCase()}';
}

import 'dart:convert';

import '../../models/repeat_mode.dart';
import 'database.dart';

/// Typed access to the key/value settings table.
class SettingsRepository {
  SettingsRepository(this._db);

  final AppDatabase _db;

  static const _musicFolders = 'musicFolders';
  static const _hiddenFolders = 'hiddenFolders';
  static const _hiddenSongs = 'hiddenSongs';
  static const _lastSongPath = 'lastSongPath';
  static const _lastPositionMs = 'lastPositionMs';
  static const _shuffle = 'shuffle';
  static const _repeatMode = 'repeatMode';
  static const _themeMode = 'themeMode';

  Future<List<String>> getMusicFolders() async {
    final raw = await _get(_musicFolders);
    if (raw == null) return const [];
    return (jsonDecode(raw) as List).cast<String>();
  }

  Future<void> setMusicFolders(List<String> folders) =>
      _set(_musicFolders, jsonEncode(folders));

  /// Folders whose songs are hidden from the library.
  Future<Set<String>> getHiddenFolders() async {
    final raw = await _get(_hiddenFolders);
    if (raw == null) return const {};
    return (jsonDecode(raw) as List).cast<String>().toSet();
  }

  Future<void> setHiddenFolders(Set<String> folders) =>
      _set(_hiddenFolders, jsonEncode(folders.toList()));

  /// Paths of single songs hidden from the library.
  Future<Set<String>> getHiddenSongs() async {
    final raw = await _get(_hiddenSongs);
    if (raw == null) return const {};
    return (jsonDecode(raw) as List).cast<String>().toSet();
  }

  Future<void> setHiddenSongs(Set<String> paths) =>
      _set(_hiddenSongs, jsonEncode(paths.toList()));

  Future<String?> getLastSongPath() => _get(_lastSongPath);

  Future<Duration> getLastPosition() async => Duration(
    milliseconds: int.tryParse(await _get(_lastPositionMs) ?? '') ?? 0,
  );

  /// Remembers what was playing, so the app can continue from there.
  Future<void> setLastPlayed(String songPath, Duration position) {
    return _db.batch((batch) {
      batch.insertAllOnConflictUpdate(_db.settings, [
        SettingsCompanion.insert(key: _lastSongPath, value: songPath),
        SettingsCompanion.insert(
          key: _lastPositionMs,
          value: '${position.inMilliseconds}',
        ),
      ]);
    });
  }

  Future<bool> getShuffle() async => await _get(_shuffle) == 'true';

  Future<void> setShuffle(bool enabled) => _set(_shuffle, '$enabled');

  Future<PlayerRepeatMode> getRepeatMode() async {
    final raw = await _get(_repeatMode);
    return PlayerRepeatMode.values.asNameMap()[raw] ?? PlayerRepeatMode.off;
  }

  Future<void> setRepeatMode(PlayerRepeatMode mode) =>
      _set(_repeatMode, mode.name);

  /// 'dark', 'light' or 'system'. Defaults to dark.
  Future<String> getThemeMode() async => await _get(_themeMode) ?? 'dark';

  Future<void> setThemeMode(String mode) => _set(_themeMode, mode);

  Future<String?> _get(String key) async {
    final row = await (_db.select(
      _db.settings,
    )..where((s) => s.key.equals(key))).getSingleOrNull();
    return row?.value;
  }

  Future<void> _set(String key, String value) => _db
      .into(_db.settings)
      .insertOnConflictUpdate(SettingsCompanion.insert(key: key, value: value));
}

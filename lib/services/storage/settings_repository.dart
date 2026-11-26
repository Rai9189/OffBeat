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
  static const _skin = 'skin';
  static const _backdrop = 'backdrop';
  static const _accent = 'accent';
  static const _accentFromCover = 'accentFromCover';
  static const _speed = 'speed';
  static const _pitch = 'pitch';
  static const _fadeMs = 'fadeMs';
  static const _soundEffects = 'soundEffects';
  static const _librarySort = 'librarySort';
  static const _reduceBlur = 'reduceBlur';
  static const _online = 'online';
  static const _lyricsScript = 'lyricsScript';
  static const _romajiFixes = 'romajiFixes:';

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

  /// Playback speed, 1 = normal.
  Future<double> getSpeed() async =>
      double.tryParse(await _get(_speed) ?? '') ?? 1;

  Future<void> setSpeed(double speed) => _set(_speed, '$speed');

  /// Pitch in semitones, 0 = normal.
  Future<double> getPitch() async =>
      double.tryParse(await _get(_pitch) ?? '') ?? 0;

  Future<void> setPitch(double semitones) => _set(_pitch, '$semitones');

  /// Fade between songs; zero is off.
  Future<Duration> getFade() async =>
      Duration(milliseconds: int.tryParse(await _get(_fadeMs) ?? '') ?? 0);

  Future<void> setFade(Duration fade) =>
      _set(_fadeMs, '${fade.inMilliseconds}');

  /// Equalizer and bass boost as JSON (sound_provider.dart).
  Future<String?> getSoundEffects() => _get(_soundEffects);

  Future<void> setSoundEffects(String json) => _set(_soundEffects, json);

  /// How the library is sorted, as JSON (song_filter.dart).
  Future<String?> getLibrarySort() => _get(_librarySort);

  Future<void> setLibrarySort(String json) => _set(_librarySort, json);

  /// 'dark', 'light' or 'system'. Defaults to dark.
  Future<String> getThemeMode() async => await _get(_themeMode) ?? 'dark';

  Future<void> setThemeMode(String mode) => _set(_themeMode, mode);

  /// Skin name (theme.dart), or null for the default skin.
  Future<String?> getSkin() => _get(_skin);

  Future<void> setSkin(String skin) => _set(_skin, skin);

  /// Look › Background as JSON (kind, dim, blur, photo); null when unset.
  Future<String?> getBackdrop() => _get(_backdrop);

  Future<void> setBackdrop(String json) => _set(_backdrop, json);

  /// Accent color as ARGB, or null for the OffBeat orange.
  Future<int?> getAccent() async => int.tryParse(await _get(_accent) ?? '');

  Future<void> setAccent(int argb) => _set(_accent, '$argb');

  Future<bool> getAccentFromCover() async =>
      await _get(_accentFromCover) == 'true';

  Future<void> setAccentFromCover(bool enabled) =>
      _set(_accentFromCover, '$enabled');

  /// How lyrics in other scripts show: original, romanized or both.
  Future<String?> getLyricsScript() => _get(_lyricsScript);

  Future<void> setLyricsScript(String script) => _set(_lyricsScript, script);

  /// Readings fixed by hand in one song's romaji: word as written → romaji.
  Future<Map<String, String>> getRomajiFixes(String songPath) async {
    final raw = await _get('$_romajiFixes$songPath');
    if (raw == null) return {};
    return (jsonDecode(raw) as Map<String, dynamic>).cast<String, String>();
  }

  Future<void> setRomajiFixes(String songPath, Map<String, String> fixes) =>
      _set('$_romajiFixes$songPath', jsonEncode(fixes));

  /// Whether online features (YouTube) are on. Off unless switched on.
  Future<bool> getOnline() async => await _get(_online) == 'true';

  Future<void> setOnline(bool enabled) => _set(_online, '$enabled');

  /// Solid bars and menus instead of frosted glass, for slower phones.
  Future<bool> getReduceBlur() async => await _get(_reduceBlur) == 'true';

  Future<void> setReduceBlur(bool enabled) => _set(_reduceBlur, '$enabled');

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

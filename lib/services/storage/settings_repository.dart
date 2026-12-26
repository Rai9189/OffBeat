import 'dart:convert';

import 'package:drift/drift.dart';

import '../../models/repeat_mode.dart';
import 'database.dart';

/// Typed access to the key/value settings table.
/// A song's own speed (1 = normal) and pitch (semitones).
/// Speed, pitch, the voice's colour (natural vocals' formant) and whether
/// natural vocals is on, kept for one song.
typedef SongSound = ({
  double speed,
  double pitch,
  double formant,
  bool natural,
});

class SettingsRepository {
  SettingsRepository(this._db);

  final AppDatabase _db;

  static const _musicFolders = 'musicFolders';
  static const _hiddenFolders = 'hiddenFolders';
  static const _hiddenSongs = 'hiddenSongs';
  static const _romajiHintOff = 'romajiHintOff';
  static const _customVersions = 'customVersions';
  static const _editAfterDownload = 'editAfterDownload';
  static const downloadFolderKey = 'downloadFolder';
  static const _karaokeVocals = 'karaokeVocals';
  static const karaokeLimitKey = 'karaokeLimit';
  static const syncReadyKey = 'syncReady';
  static const _naturalVocals = 'naturalVocals';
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
  static const _volume = 'volume';
  static const _soundEffects = 'soundEffects';
  static const _librarySort = 'librarySort';
  static const _reduceBlur = 'reduceBlur';
  static const _reduceMotion = 'reduceMotion';
  static const _lyricsScript = 'lyricsScript';
  static const _updatePopup = 'updatePopup';
  static const _updateCheck = 'updateCheck';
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

  /// Songs whose "These lyrics look like romaji" hint was closed.
  Future<Set<String>> getRomajiHintOff() async {
    final raw = await _get(_romajiHintOff);
    if (raw == null) return const {};
    return (jsonDecode(raw) as List).cast<String>().toSet();
  }

  Future<void> setRomajiHintOff(Set<String> paths) =>
      _set(_romajiHintOff, jsonEncode(paths.toList()));

  /// Versions typed in by hand (Custom…), kept for the version menu.
  Future<Set<String>> getCustomVersions() async {
    final raw = await _get(_customVersions);
    if (raw == null) return const {};
    return (jsonDecode(raw) as List).cast<String>().toSet();
  }

  Future<void> setCustomVersions(Set<String> versions) =>
      _set(_customVersions, jsonEncode(versions.toList()));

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

  /// Pitch in semitones for songs that keep no sound of their own, 0 = normal.
  Future<double> getPitch() async =>
      double.tryParse(await _get(_pitch) ?? '') ?? 0;

  Future<void> setPitch(double semitones) => _set(_pitch, '$semitones');

  /// Fade between songs; zero is off.
  Future<Duration> getFade() async =>
      Duration(milliseconds: int.tryParse(await _get(_fadeMs) ?? '') ?? 0);

  Future<void> setFade(Duration fade) =>
      _set(_fadeMs, '${fade.inMilliseconds}');

  /// OffBeat's own volume (the laptop's slider), 0 to 1.
  Future<double> getVolume() async =>
      double.tryParse(await _get(_volume) ?? '') ?? 1;

  Future<void> setVolume(double volume) => _set(_volume, '$volume');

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

  /// Japanese readings the phone's dictionary worked out, by lyric line:
  /// each line's words and their kana readings, one after the other.
  /// Synced, so a computer without a Japanese dictionary reads the same.
  static const readingPrefix = 'ja:';

  /// The saved readings of those [lines] that have one.
  Future<Map<String, List<String>>> getReadings(Iterable<String> lines) async {
    final keys = {for (final line in lines) '$readingPrefix$line'};
    if (keys.isEmpty) return {};
    final rows = await (_db.select(
      _db.settings,
    )..where((s) => s.key.isIn(keys))).get();
    return {
      for (final row in rows)
        row.key.substring(readingPrefix.length): (jsonDecode(row.value) as List)
            .cast<String>(),
    };
  }

  /// Saves [readings] (line → words and readings), keeping any others.
  Future<void> putReadings(Map<String, List<String>> readings) =>
      _db.batch((batch) {
        for (final MapEntry(:key, :value) in readings.entries) {
          batch.insert(
            _db.settings,
            SettingsCompanion.insert(
              key: '$readingPrefix$key',
              value: jsonEncode(value),
            ),
            mode: InsertMode.insertOrReplace,
          );
        }
      });

  /// Hands the romaji fixes of a renamed or moved song to its new path.
  Future<void> moveRomajiFixes(String from, String to) async {
    final raw = await _get('$_romajiFixes$from');
    if (raw == null) return;
    await _set('$_romajiFixes$to', raw);
    await (_db.delete(
      _db.settings,
    )..where((s) => s.key.equals('$_romajiFixes$from'))).go();
  }

  /// The speed, pitch and formant kept for one song with "Remember for this
  /// song"; songs without play at the usual speed and their own pitch.
  static const songSoundPrefix = 'sound:';

  Future<SongSound?> getSongSound(String songPath) async {
    final raw = await _get('$songSoundPrefix$songPath');
    return raw == null ? null : _songSound(raw);
  }

  /// Every song's kept sound, by path: few songs keep one, and a song
  /// starting must have its sound at once (song_sound_provider.dart).
  Future<Map<String, SongSound>> getAllSongSounds() async {
    final rows = await (_db.select(
      _db.settings,
    )..where((s) => s.key.like('$songSoundPrefix%'))).get();
    return {
      for (final row in rows)
        row.key.substring(songSoundPrefix.length): _songSound(row.value),
    };
  }

  static SongSound _songSound(String raw) {
    final saved = jsonDecode(raw) as Map<String, dynamic>;
    return (
      speed: (saved['speed'] as num?)?.toDouble() ?? 1,
      pitch: (saved['pitch'] as num?)?.toDouble() ?? 0,
      formant: (saved['formant'] as num?)?.toDouble() ?? 0,
      // Kept before it could be turned off per song: on.
      natural: saved['natural'] as bool? ?? true,
    );
  }

  /// Keeps [sound] for the song, or forgets it with null.
  Future<void> setSongSound(String songPath, SongSound? sound) async {
    if (sound != null) {
      return _set(
        '$songSoundPrefix$songPath',
        jsonEncode({
          'speed': sound.speed,
          'pitch': sound.pitch,
          if (sound.formant != 0) 'formant': sound.formant,
          if (!sound.natural) 'natural': false,
        }),
      );
    }
    await (_db.delete(
      _db.settings,
    )..where((s) => s.key.equals('$songSoundPrefix$songPath'))).go();
  }

  Future<void> moveSongSound(String from, String to) async {
    final sound = await getSongSound(from);
    if (sound == null) return;
    await setSongSound(to, sound);
    await setSongSound(from, null);
  }

  /// Where downloads and songs sent from the phone go (laptop); null for
  /// the usual Music\OffBeat.
  Future<String?> getDownloadFolder() => _get(downloadFolderKey);

  Future<void> setDownloadFolder(String folder) =>
      _set(downloadFolderKey, folder);

  /// Open Edit song when a download finishes (laptop).
  Future<bool> getEditAfterDownload() async =>
      await _get(_editAfterDownload) == 'true';

  Future<void> setEditAfterDownload(bool enabled) =>
      _set(_editAfterDownload, '$enabled');

  /// How much of the singer karaoke leaves, 0 to 1.
  Future<double> getKaraokeVocals() async =>
      double.tryParse(await _get(_karaokeVocals) ?? '') ?? 0;

  Future<void> setKaraokeVocals(double vocals) =>
      _set(_karaokeVocals, '$vocals');

  /// Bytes the karaoke songs may take on the phone.
  Future<int> getKaraokeLimit() async =>
      int.tryParse(await _get(karaokeLimitKey) ?? '') ?? 2 << 30;

  Future<void> setKaraokeLimit(int bytes) => _set(karaokeLimitKey, '$bytes');

  /// The laptop is there for its paired phones whenever OffBeat is open. On
  /// unless turned off.
  Future<bool> getSyncReady() async => await _get(syncReadyKey) != 'false';

  Future<void> setSyncReady(bool enabled) => _set(syncReadyKey, '$enabled');

  /// Moving the pitch keeps the singer's own voice (natural vocals). On
  /// unless turned off.
  Future<bool> getNaturalVocals() async =>
      await _get(_naturalVocals) != 'false';

  Future<void> setNaturalVocals(bool enabled) =>
      _set(_naturalVocals, '$enabled');

  /// Solid bars and menus instead of frosted glass, for slower phones.
  Future<bool> getReduceBlur() async => await _get(_reduceBlur) == 'true';

  Future<void> setReduceBlur(bool enabled) => _set(_reduceBlur, '$enabled');

  Future<bool> getReduceMotion() async => await _get(_reduceMotion) == 'true';

  Future<void> setReduceMotion(bool enabled) => _set(_reduceMotion, '$enabled');

  /// A pop-up for a new OffBeat rather than a short message. On unless
  /// turned off.
  Future<bool> getUpdatePopup() async => await _get(_updatePopup) != 'false';

  Future<void> setUpdatePopup(bool enabled) => _set(_updatePopup, '$enabled');

  /// What the last look for a new version found (JSON, UpdateNotifier's).
  Future<String?> getUpdateCheck() => _get(_updateCheck);

  Future<void> setUpdateCheck(String json) => _set(_updateCheck, json);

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

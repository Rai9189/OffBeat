import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/storage/settings_repository.dart';
import 'database_provider.dart';
import 'player_provider.dart';

/// Speed and pitch, by song. "Remember for this song" keeps both for the
/// song playing. Songs without play at the usual speed (one for them all,
/// remembered) and their own pitch: a pitch change without Remember lasts
/// until the next song. The state says whether the current song keeps its
/// own. Watch it once (HomeScreen does).
final songSoundProvider = NotifierProvider<SongSoundNotifier, bool>(
  SongSoundNotifier.new,
);

class SongSoundNotifier extends Notifier<bool> {
  String? _path;

  SettingsRepository get _settings => ref.read(settingsRepositoryProvider);

  @override
  bool build() {
    final handler = ref.watch(audioHandlerProvider);
    final songs = handler.currentSongStream
        .map((song) => song?.path)
        .distinct()
        .listen(_songChanged);
    ref.onDispose(songs.cancel);
    return false;
  }

  Future<void> _songChanged(String? path) async {
    _path = path;
    final kept = path == null ? null : await _settings.getSongSound(path);
    final usual = await _settings.getSpeed();
    if (!ref.mounted || path != _path) return;
    state = kept != null;
    final handler = ref.read(audioHandlerProvider);
    await handler.setSpeed(kept?.speed ?? usual);
    await handler.setPitch(kept?.pitch ?? 0);
  }

  /// Sets the speed: the song's own when it keeps one, else the usual one.
  Future<void> setSpeed(double speed) async {
    await ref.read(audioHandlerProvider).setSpeed(speed);
    state ? await _keep() : await _settings.setSpeed(speed);
  }

  /// Sets the pitch; kept for the song when it keeps its own.
  Future<void> setPitch(double semitones) async {
    await ref.read(audioHandlerProvider).setPitch(semitones);
    if (state) await _keep();
  }

  /// Keeps the speed and pitch now playing for this song, or forgets them:
  /// then the song goes back to the usual speed, and keeps its pitch only
  /// until the next song.
  Future<void> setRemember(bool remember) async {
    final path = _path;
    if (path == null) return;
    state = remember;
    if (remember) return _keep();
    await _settings.setSongSound(path, null);
    await ref.read(audioHandlerProvider).setSpeed(await _settings.getSpeed());
  }

  Future<void> _keep() async {
    final path = _path;
    if (path == null) return;
    final handler = ref.read(audioHandlerProvider);
    await _settings.setSongSound(path, (
      speed: handler.speed,
      pitch: handler.pitch,
    ));
  }
}

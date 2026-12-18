import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/storage/settings_repository.dart';
import 'database_provider.dart';
import 'natural_vocals_provider.dart';
import 'player_provider.dart';

/// Speed, pitch, formant and natural vocals, by song. "Remember for this song" keeps them
/// for the song playing. Songs without play at the usual speed and pitch
/// (one of each for them all, remembered) and their own formant: a change of
/// that without Remember lasts until the next song. The state says whether the
/// current song keeps its own. Watch it once (HomeScreen does).
final songSoundProvider = NotifierProvider<SongSoundNotifier, bool>(
  SongSoundNotifier.new,
);

class SongSoundNotifier extends Notifier<bool> {
  String? _path;

  SettingsRepository get _settings => ref.read(settingsRepositoryProvider);

  /// The songs' kept sounds and the usual speed and pitch, read at the start, so a
  /// song starts in its own sound at once (see [AudioPlayerHandler.soundFor])
  /// rather than a moment later in the last one's.
  Map<String, SongSound> _kept = {};
  double _usual = 1;
  double _usualPitch = 0;

  @override
  bool build() {
    final handler = ref.watch(audioHandlerProvider);
    handler.soundFor = (path) {
      final kept = _kept[path];
      return (speed: kept?.speed ?? _usual, pitch: kept?.pitch ?? _usualPitch);
    };
    void follow() {
      // A file swap (karaoke, natural vocals) moves the queue about for a
      // moment; the song changes only when the one playing does.
      if (handler.swappingFile) return;
      final path = handler.currentSong?.path;
      if (path != _path) _songChanged(path);
    }

    final songs = handler.currentSongStream.listen((_) => follow());
    // A song changed during a swap is seen once it is over.
    final swaps = handler.swappedStream.listen((_) => follow());
    ref.onDispose(() {
      songs.cancel();
      swaps.cancel();
      handler.soundFor = null;
    });
    () async {
      final kept = await _settings.getAllSongSounds();
      final usual = await _settings.getSpeed();
      final usualPitch = await _settings.getPitch();
      if (!ref.mounted) return;
      // Kept meanwhile goes over what was read.
      _kept = {...kept, ..._kept};
      _usual = usual;
      _usualPitch = usualPitch;
    }();
    return false;
  }

  Future<void> _songChanged(String? path) async {
    _path = path;
    // What's known now, at once; then what's saved, which differs only
    // after a rename or move took the kept sound to the new path.
    _apply(path == null ? null : _kept[path], _usual, _usualPitch);
    final kept = path == null ? null : await _settings.getSongSound(path);
    final usual = await _settings.getSpeed();
    final usualPitch = await _settings.getPitch();
    if (!ref.mounted || path != _path) return;
    if (path != null && kept != null) _kept[path] = kept;
    if (path != null && kept == null) _kept.remove(path);
    _usual = usual;
    _usualPitch = usualPitch;
    _apply(kept, usual, usualPitch);
  }

  void _apply(SongSound? kept, double usual, double usualPitch) {
    state = kept != null;
    ref.read(naturalVocalsProvider.notifier).useForSong(kept?.natural);
    final handler = ref.read(audioHandlerProvider);
    // Only what changed: each set is news to the listeners.
    final speed = kept?.speed ?? usual;
    if (handler.speed != speed) handler.setSpeed(speed);
    final pitch = kept?.pitch ?? usualPitch;
    if (handler.pitch != pitch) handler.setPitch(pitch);
    final formant = kept?.formant ?? 0;
    if (handler.formant != formant) handler.setFormant(formant);
  }

  /// Sets the speed: the song's own when it keeps one, else the usual one.
  Future<void> setSpeed(double speed) async {
    await ref.read(audioHandlerProvider).setSpeed(speed);
    if (state) return _keep();
    _usual = speed;
    await _settings.setSpeed(speed);
  }

  /// Sets the pitch: the song's own when it keeps one, else the usual one.
  Future<void> setPitch(double semitones) async {
    await ref.read(audioHandlerProvider).setPitch(semitones);
    if (state) return _keep();
    _usualPitch = semitones;
    await _settings.setPitch(semitones);
  }

  /// Sets the formant; kept for the song when it keeps its own.
  Future<void> setFormant(double semitones) async {
    await ref.read(audioHandlerProvider).setFormant(semitones);
    if (state) await _keep();
  }

  /// Natural vocals on or off; kept for the song when it keeps its own.
  Future<void> setNatural(bool on) async {
    await ref.read(naturalVocalsProvider.notifier).setOn(on, forSong: state);
    if (state) await _keep();
  }

  /// Keeps the speed, pitch, formant and natural vocals now playing for this song, or
  /// forgets them: then the song goes back to the usual speed and pitch, and
  /// keeps its formant only until the next song.
  Future<void> setRemember(bool remember) async {
    final path = _path;
    if (path == null) return;
    state = remember;
    if (remember) return _keep();
    _kept.remove(path);
    await _settings.setSongSound(path, null);
    final handler = ref.read(audioHandlerProvider);
    await handler.setSpeed(_usual);
    await handler.setPitch(_usualPitch);
  }

  Future<void> _keep() async {
    final path = _path;
    if (path == null) return;
    final handler = ref.read(audioHandlerProvider);
    final sound = (
      speed: handler.speed,
      pitch: handler.pitch,
      formant: handler.formant,
      natural: ref.read(naturalVocalsProvider).on,
    );
    _kept[path] = sound;
    await _settings.setSongSound(path, sound);
  }
}

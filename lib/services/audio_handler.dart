import 'package:just_audio/just_audio.dart';

import '../models/repeat_mode.dart';
import '../models/song.dart';

/// Wraps the audio player and its queue.
///
/// Screens never talk to just_audio directly; they go through
/// `player_provider.dart`, which uses this class. In week 5 this becomes an
/// audio_service handler so playback keeps running in the background.
class OffBeatAudioHandler {
  /// When a file can't be played, skip to the next one (up to 3 in a row)
  /// instead of stopping.
  final AudioPlayer _player = AudioPlayer(maxSkipsOnError: 3);
  List<Song> _queue = const [];

  List<Song> get queue => _queue;

  /// Songs that failed to play (broken or deleted files).
  Stream<Song> get failedSongStream => _player.errorStream
      .map((error) => error.index)
      .where((index) => index != null && index < _queue.length)
      .map((index) => _queue[index!]);

  Stream<PlayerState> get playerStateStream => _player.playerStateStream;
  Stream<Duration> get positionStream => _player.positionStream;
  Stream<Duration?> get durationStream => _player.durationStream;

  Stream<bool> get shuffleStream => _player.shuffleModeEnabledStream;

  Stream<PlayerRepeatMode> get repeatModeStream =>
      _player.loopModeStream.map(_toRepeatMode);

  /// The song that is playing (or paused) right now.
  Stream<Song?> get currentSongStream => _player.currentIndexStream.map(
    (index) => index != null && index < _queue.length ? _queue[index] : null,
  );

  /// Plays [songs] as the queue, starting at [index].
  ///
  /// When the same list is already loaded, it only jumps to [index].
  Future<void> playQueue(List<Song> songs, int index) async {
    if (songs.isEmpty || index < 0 || index >= songs.length) return;

    if (!identical(songs, _queue)) {
      _queue = songs;
      await _player.setAudioSources([
        for (final song in songs) AudioSource.file(song.path, tag: song),
      ], initialIndex: index);
    } else {
      await _player.seek(Duration.zero, index: index);
    }
    // play() only completes when playback stops, so don't await it.
    _player.play();
  }

  void play() => _player.play();

  Future<void> pause() => _player.pause();

  Future<void> seek(Duration position) => _player.seek(position);

  /// Goes to the next song. On the last song (with repeat off) nothing
  /// happens; with repeat all, it wraps around to the first song.
  Future<void> next() async {
    if (_player.hasNext) await _player.seekToNext();
  }

  /// Like most music players: after the first 3 seconds, Previous goes back
  /// to the start of the song; otherwise it goes to the previous song.
  Future<void> previous() async {
    if (restartsOnPrevious(_player.position) || !_player.hasPrevious) {
      await _player.seek(Duration.zero);
    } else {
      await _player.seekToPrevious();
    }
  }

  Future<void> setShuffle(bool enabled) async {
    // Make a fresh random order each time shuffle is switched on.
    if (enabled) await _player.shuffle();
    await _player.setShuffleModeEnabled(enabled);
  }

  Future<void> toggleShuffle() => setShuffle(!_player.shuffleModeEnabled);

  Future<void> setRepeatMode(PlayerRepeatMode mode) =>
      _player.setLoopMode(_toLoopMode(mode));

  Future<void> cycleRepeatMode() =>
      setRepeatMode(_toRepeatMode(_player.loopMode).next);

  Future<void> dispose() => _player.dispose();

  static PlayerRepeatMode _toRepeatMode(LoopMode mode) => switch (mode) {
    LoopMode.off => PlayerRepeatMode.off,
    LoopMode.all => PlayerRepeatMode.all,
    LoopMode.one => PlayerRepeatMode.one,
  };

  static LoopMode _toLoopMode(PlayerRepeatMode mode) => switch (mode) {
    PlayerRepeatMode.off => LoopMode.off,
    PlayerRepeatMode.all => LoopMode.all,
    PlayerRepeatMode.one => LoopMode.one,
  };
}

/// Whether pressing Previous at [position] restarts the current song.
bool restartsOnPrevious(Duration position) =>
    position > const Duration(seconds: 3);

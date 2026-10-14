import 'package:audio_service/audio_service.dart';
import 'package:just_audio/just_audio.dart';

import '../models/repeat_mode.dart';
import '../models/song.dart';

/// The app's single audio player and its queue.
///
/// It is an audio_service handler: on Android the system notification, lock
/// screen and headset buttons call the same methods as the app's buttons.
/// Screens never talk to just_audio directly; they go through
/// `player_provider.dart`, which uses this class.
class OffBeatAudioHandler extends BaseAudioHandler with SeekHandler {
  OffBeatAudioHandler() {
    // Keep the system's view of the player (notification, lock screen) in
    // sync with just_audio.
    _player.playbackEventStream.listen(
      (_) => _broadcastState(),
      onError: (Object _) => _broadcastState(),
    );
    _player.playingStream.listen((_) => _broadcastState());
    _player.shuffleModeEnabledStream.listen((_) => _broadcastState());
    _player.loopModeStream.listen((_) => _broadcastState());
  }

  /// When a file can't be played, skip to the next one (up to 3 in a row)
  /// instead of stopping.
  final AudioPlayer _player = AudioPlayer(maxSkipsOnError: 3);
  List<Song> _queue = const [];

  List<Song> get songs => _queue;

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

  /// The song that is loaded right now (playing or paused).
  Song? get currentSong {
    final index = _player.currentIndex;
    return index != null && index < _queue.length ? _queue[index] : null;
  }

  Duration get position => _player.position;
  Duration? get duration => _player.duration;
  bool get playing => _player.playing;
  bool get shuffleEnabled => _player.shuffleModeEnabled;
  PlayerRepeatMode get repeatMode => _toRepeatMode(_player.loopMode);

  /// Plays [songs] as the queue, starting at [index].
  ///
  /// When the same songs are already loaded, it only jumps to [index].
  Future<void> playQueue(List<Song> songs, int index) async {
    if (songs.isEmpty || index < 0 || index >= songs.length) return;

    if (_sameSongs(songs, _queue)) {
      await _player.seek(Duration.zero, index: index);
    } else {
      await loadQueue(songs, index);
    }
    await play();
  }

  /// Loads [songs] as the queue at [index] and [position] without playing,
  /// e.g. to continue where the user left off.
  Future<void> loadQueue(
    List<Song> songs,
    int index, {
    Duration position = Duration.zero,
  }) async {
    if (songs.isEmpty || index < 0 || index >= songs.length) return;
    _queue = songs;
    queue.add([for (final song in songs) _toMediaItem(song)]);
    await _player.setAudioSources(
      [for (final song in songs) AudioSource.file(song.path, tag: song)],
      initialIndex: index,
      initialPosition: position,
    );
  }

  @override
  Future<void> play() async {
    // just_audio's play() only completes when playback stops, so don't
    // await it.
    _player.play();
  }

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> stop() async {
    await _player.stop();
    await super.stop();
  }

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  /// Goes to the next song. On the last song (with repeat off) nothing
  /// happens; with repeat all, it wraps around to the first song.
  @override
  Future<void> skipToNext() async {
    if (_player.hasNext) await _player.seekToNext();
  }

  /// Like most music players: after the first 3 seconds, Previous goes back
  /// to the start of the song; otherwise it goes to the previous song.
  @override
  Future<void> skipToPrevious() async {
    if (restartsOnPrevious(_player.position) || !_player.hasPrevious) {
      await _player.seek(Duration.zero);
    } else {
      await _player.seekToPrevious();
    }
  }

  @override
  Future<void> skipToQueueItem(int index) async {
    if (index < 0 || index >= _queue.length) return;
    await _player.seek(Duration.zero, index: index);
  }

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) =>
      setShuffle(shuffleMode != AudioServiceShuffleMode.none);

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) =>
      setPlayerRepeatMode(switch (repeatMode) {
        AudioServiceRepeatMode.none => PlayerRepeatMode.off,
        AudioServiceRepeatMode.one => PlayerRepeatMode.one,
        AudioServiceRepeatMode.all ||
        AudioServiceRepeatMode.group => PlayerRepeatMode.all,
      });

  Future<void> setShuffle(bool enabled) async {
    // Make a fresh random order each time shuffle is switched on.
    if (enabled) await _player.shuffle();
    await _player.setShuffleModeEnabled(enabled);
  }

  Future<void> toggleShuffle() => setShuffle(!_player.shuffleModeEnabled);

  Future<void> setPlayerRepeatMode(PlayerRepeatMode mode) =>
      _player.setLoopMode(_toLoopMode(mode));

  Future<void> cycleRepeatMode() =>
      setPlayerRepeatMode(_toRepeatMode(_player.loopMode).next);

  Future<void> dispose() => _player.dispose();

  void _broadcastState() {
    final index = _player.currentIndex;
    final playing = _player.playing;

    if (index != null && index < _queue.length) {
      final item = _toMediaItem(_queue[index]);
      if (mediaItem.value?.id != item.id) mediaItem.add(item);
    }

    playbackState.add(
      playbackState.value.copyWith(
        controls: [
          MediaControl.skipToPrevious,
          if (playing) MediaControl.pause else MediaControl.play,
          MediaControl.skipToNext,
        ],
        systemActions: const {
          MediaAction.seek,
          MediaAction.seekForward,
          MediaAction.seekBackward,
        },
        androidCompactActionIndices: const [0, 1, 2],
        processingState: switch (_player.processingState) {
          ProcessingState.idle => AudioProcessingState.idle,
          ProcessingState.loading => AudioProcessingState.loading,
          ProcessingState.buffering => AudioProcessingState.buffering,
          ProcessingState.ready => AudioProcessingState.ready,
          ProcessingState.completed => AudioProcessingState.completed,
        },
        playing: playing,
        updatePosition: _player.position,
        bufferedPosition: _player.bufferedPosition,
        speed: _player.speed,
        queueIndex: index,
        shuffleMode: _player.shuffleModeEnabled
            ? AudioServiceShuffleMode.all
            : AudioServiceShuffleMode.none,
        repeatMode: switch (_player.loopMode) {
          LoopMode.off => AudioServiceRepeatMode.none,
          LoopMode.one => AudioServiceRepeatMode.one,
          LoopMode.all => AudioServiceRepeatMode.all,
        },
      ),
    );
  }

  static bool _sameSongs(List<Song> a, List<Song> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].path != b[i].path) return false;
    }
    return true;
  }

  /// What the notification and lock screen show for [song].
  static MediaItem _toMediaItem(Song song) => MediaItem(
    id: song.path,
    title: song.title,
    artist: song.artist,
    album: song.album,
    duration: song.duration,
    artUri: song.coverPath == null ? null : Uri.file(song.coverPath!),
  );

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

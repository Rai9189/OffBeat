import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';

import '../models/repeat_mode.dart';
import '../models/song.dart';
import '../services/audio_handler.dart';
import '../services/lyrics_loader.dart';
import 'library_provider.dart';

/// The app-wide audio handler. It is created once in `main.dart` (through
/// audio_service on Android) and passed in with `overrideWithValue`.
final audioHandlerProvider = Provider<OffBeatAudioHandler>(
  (ref) => throw UnimplementedError('Override audioHandlerProvider in main()'),
);

final _playingSongProvider = StreamProvider<Song?>(
  (ref) => ref.watch(audioHandlerProvider).currentSongStream,
);

/// The song that is playing (or paused), with its tags as saved in the
/// library, so an edit shows at once. The player's own copy of a song
/// doesn't change.
/// Where the queue was started from ("Road trip", "Favorites", "Library"),
/// shown on Now Playing. Null when unknown, e.g. after a restart.
final playingFromProvider = NotifierProvider<PlayingFrom, String?>(
  PlayingFrom.new,
);

class PlayingFrom extends Notifier<String?> {
  @override
  String? build() => null;

  void set(String? from) => state = from;
}

/// Plays a part of a song while the queue waits, as behind Replay (see
/// [OffBeatAudioHandler.playClip]); null where there is no real player.
final clipPlayerProvider =
    Provider<
      ({Future<void> Function(Song song) play, Future<void> Function() stop})?
    >((ref) {
      final handler = ref.watch(audioHandlerProvider);
      return (play: handler.playClip, stop: handler.stopClip);
    });

final currentSongProvider = NotifierProvider<_CurrentSong, AsyncValue<Song?>>(
  _CurrentSong.new,
);

class _CurrentSong extends Notifier<AsyncValue<Song?>> {
  @override
  AsyncValue<Song?> build() => ref.watch(_playingSongProvider).whenData((song) {
    if (song == null) return null;
    final library = ref.watch(allSongsProvider).value ?? const <Song>[];
    return library.where((s) => s.path == song.path).firstOrNull ?? song;
  });

  // Songs are equal by path, so Riverpod's usual == check took an edited
  // song (new cover or title) for the same one and the player bar kept
  // the old look until something else rebuilt it.
  @override
  bool updateShouldNotify(AsyncValue<Song?> previous, AsyncValue<Song?> next) =>
      !identical(previous, next);
}

final speedProvider = StreamProvider<double>(
  (ref) => ref.watch(audioHandlerProvider).speedStream,
);

/// The pitch in semitones.
final pitchProvider = StreamProvider<double>(
  (ref) => ref.watch(audioHandlerProvider).pitchStream,
);

/// A swap of the player's files (karaoke, natural vocals) is over.
final fileSwapProvider = StreamProvider<int>(
  (ref) => ref.watch(audioHandlerProvider).swappedStream,
);

/// The voice's colour for natural vocals, in semitones.
final formantProvider = StreamProvider<double>(
  (ref) => ref.watch(audioHandlerProvider).formantStream,
);

/// How long songs fade in and out; zero is off.
final fadeProvider = StreamProvider<Duration>(
  (ref) => ref.watch(audioHandlerProvider).fadeStream,
);

/// OffBeat's own volume, 0 to 1 (the laptop's slider).
final volumeProvider = StreamProvider<double>(
  (ref) => ref.watch(audioHandlerProvider).volumeStream,
);

final playerStateProvider = StreamProvider<PlayerState>(
  (ref) => ref.watch(audioHandlerProvider).playerStateStream,
);

final positionProvider = StreamProvider<Duration>(
  (ref) => ref.watch(audioHandlerProvider).positionStream,
);

final durationProvider = StreamProvider<Duration?>(
  (ref) => ref.watch(audioHandlerProvider).durationStream,
);

final failedSongProvider = StreamProvider<Song>(
  (ref) => ref.watch(audioHandlerProvider).failedSongStream,
);

final shuffleProvider = StreamProvider<bool>(
  (ref) => ref.watch(audioHandlerProvider).shuffleStream,
);

final repeatModeProvider = StreamProvider<PlayerRepeatMode>(
  (ref) => ref.watch(audioHandlerProvider).repeatModeStream,
);

/// A song's lyrics, from a matching .lrc file or from inside the file.
final lyricsProvider = FutureProvider.family<Lyrics, String>(
  (ref, songPath) => loadLyrics(songPath),
);

/// Reads the next song's lyrics ahead, so the lyrics go straight from one
/// song's lines to the next instead of showing the cover while they load.
/// Watch it once (HomeScreen does).
final lyricsAheadProvider = Provider<void>((ref) {
  final queue = ref.watch(queueProvider).value;
  final index = queue?.index;
  if (queue == null || index == null || index + 1 >= queue.entries.length) {
    return;
  }
  ref.read(lyricsProvider(queue.entries[index + 1].song.path));
});

/// The queue in play order and the index of the current song.
final queueProvider = StreamProvider<({List<QueueEntry> entries, int? index})>(
  (ref) => ref.watch(audioHandlerProvider).queueStream,
);

/// Plays one part of a song for the ringtone cutter. It has its own player,
/// so the queue stays as it is; the song that was playing pauses while the
/// cutter is open and goes on after. The state is whether the part plays.
final clipPreviewProvider = NotifierProvider.autoDispose<ClipPreview, bool>(
  ClipPreview.new,
);

class ClipPreview extends Notifier<bool> {
  late AudioPlayer _player;
  StreamSubscription<Duration>? _fade;

  @override
  bool build() {
    final handler = ref.read(audioHandlerProvider);
    final resume = handler.playing;
    if (resume) handler.pause();
    _player = AudioPlayer();
    final subscription = _player.playerStateStream.listen(
      (s) =>
          state = s.playing && s.processingState != ProcessingState.completed,
    );
    ref.onDispose(() {
      subscription.cancel();
      _fade?.cancel();
      _player.dispose();
      if (resume) handler.play();
    });
    return false;
  }

  /// Plays [start]-[end] of the song at [path]; with [fade], with the same
  /// one-second fade in and out as the saved ringtone.
  Future<void> play(
    String path,
    Duration start,
    Duration end, {
    bool fade = false,
  }) async {
    await _fade?.cancel();
    _fade = null;
    await _player.setVolume(1);
    await _player.setFilePath(path);
    await _player.setClip(start: start, end: end);
    if (fade) {
      // The position counts from the start of the clip.
      _fade = _player
          .createPositionStream(
            minPeriod: const Duration(milliseconds: 50),
            maxPeriod: const Duration(milliseconds: 100),
          )
          .listen(
            (position) => _player.setVolume(
              fadeVolume(position, end - start, const Duration(seconds: 1)),
            ),
          );
    }
    // play() only finishes when playback stops, so it isn't awaited.
    _player.play();
  }

  Future<void> stop() => _player.pause();
}

/// Counts the times the song went to a spot its natural vocals, still being
/// made, don't have yet (natural_vocals_provider.dart makes them anew).
final leftLiveProvider = StreamProvider<int>(
  (ref) => ref.watch(audioHandlerProvider).leftLiveStream,
);

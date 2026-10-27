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
final currentSongProvider = Provider<AsyncValue<Song?>>(
  (ref) => ref.watch(_playingSongProvider).whenData((song) {
    if (song == null) return null;
    final library = ref.watch(allSongsProvider).value ?? const <Song>[];
    return library.where((s) => s.path == song.path).firstOrNull ?? song;
  }),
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

/// The queue in play order and the index of the current song.
final queueProvider = StreamProvider<({List<QueueEntry> entries, int? index})>(
  (ref) => ref.watch(audioHandlerProvider).queueStream,
);

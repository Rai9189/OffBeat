import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';

import '../core/utils/lrc_parser.dart';
import '../models/repeat_mode.dart';
import '../models/song.dart';
import '../services/audio_handler.dart';
import '../services/lyrics_loader.dart';

/// The app-wide audio handler. It is created once in `main.dart` (through
/// audio_service on Android) and passed in with `overrideWithValue`.
final audioHandlerProvider = Provider<OffBeatAudioHandler>(
  (ref) => throw UnimplementedError('Override audioHandlerProvider in main()'),
);

final currentSongProvider = StreamProvider<Song?>(
  (ref) => ref.watch(audioHandlerProvider).currentSongStream,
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

/// Synced lyrics for a song (from a matching .lrc file); empty when none.
final lyricsProvider = FutureProvider.family<List<LyricLine>, String>(
  (ref, songPath) => loadLyrics(songPath),
);

/// The queue in play order and the index of the current song.
final queueProvider = StreamProvider<({List<QueueEntry> entries, int? index})>(
  (ref) => ref.watch(audioHandlerProvider).queueStream,
);

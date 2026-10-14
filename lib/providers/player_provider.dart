import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';

import '../models/repeat_mode.dart';
import '../models/song.dart';
import '../services/audio_handler.dart';

final audioHandlerProvider = Provider<OffBeatAudioHandler>((ref) {
  final handler = OffBeatAudioHandler();
  ref.onDispose(handler.dispose);
  return handler;
});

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

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/utils/play_counter.dart';
import 'database_provider.dart';
import 'player_provider.dart';

/// Counts plays of the songs in the library (see [PlayCounter]). Watch it
/// once (HomeScreen does).
final playCountProvider = Provider<void>((ref) {
  final handler = ref.watch(audioHandlerProvider);
  final songs = ref.watch(songRepositoryProvider);
  final counter = PlayCounter();
  String? path;

  final subscriptions = [
    handler.currentSongStream.listen((song) {
      // Karaoke swapping the song's file is the same play going on.
      if (handler.swappingFile) return;
      path = song?.path;
      counter.reset();
    }),
    handler.positionStream.listen((position) {
      // The swap stops the song (position 0) and goes back to its spot.
      if (handler.swappingFile) return;
      if (handler.timingLyrics) return counter.reset();
      final current = path;
      if (current != null && counter.update(position, handler.duration)) {
        songs.addPlay(current);
      }
    }),
  ];

  ref.onDispose(() {
    for (final subscription in subscriptions) {
      subscription.cancel();
    }
  });
});

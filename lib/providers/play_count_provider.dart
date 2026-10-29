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
      path = song?.path;
      counter.reset();
    }),
    handler.positionStream.listen((position) {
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

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'database_provider.dart';
import 'library_provider.dart';
import 'player_provider.dart';

/// Remembers the last song, its position, shuffle and repeat, and restores
/// them when the app starts. Watch it once (HomeScreen does).
final playbackMemoryProvider = Provider<void>((ref) {
  final handler = ref.watch(audioHandlerProvider);
  final settings = ref.watch(settingsRepositoryProvider);
  final songRepo = ref.watch(songRepositoryProvider);
  final subscriptions = <StreamSubscription<Object?>>[];
  Timer? timer;
  Timer? volumeSave;
  var disposed = false;

  Future<void> saveNow() async {
    final song = handler.currentSong;
    if (song != null) await settings.setLastPlayed(song.path, handler.position);
  }

  Future<void> restoreThenTrack() async {
    final shuffle = await settings.getShuffle();
    final repeat = await settings.getRepeatMode();
    final speed = await settings.getSpeed();
    final pitch = await settings.getPitch();
    final fade = await settings.getFade();
    final volume = await settings.getVolume();
    final lastPath = await settings.getLastSongPath();
    final lastPosition = await settings.getLastPosition();
    // The queue comes back as the library, so hidden songs stay out of it.
    final songs = visibleSongs(
      await songRepo.getAll(),
      await settings.getHiddenSongs(),
      await settings.getHiddenFolders(),
    );
    if (disposed) return;

    // Only restore when nothing was started in the meantime.
    final index = songs.indexWhere((s) => s.path == lastPath);
    if (handler.currentSong == null && index >= 0) {
      try {
        await handler.loadQueue(songs, index, position: lastPosition);
      } catch (_) {
        // The file may be gone or broken; just start fresh.
      }
    }
    await handler.setShuffle(shuffle);
    await handler.setPlayerRepeatMode(repeat);
    await handler.setSpeed(speed);
    await handler.setPitch(pitch);
    handler.setFade(fade);
    await handler.setVolume(volume);
    if (disposed) return;

    // From now on, save changes.
    subscriptions
      ..add(handler.shuffleStream.skip(1).listen(settings.setShuffle))
      ..add(handler.repeatModeStream.skip(1).listen(settings.setRepeatMode))
      ..add(handler.speedStream.skip(1).listen(settings.setSpeed))
      ..add(handler.pitchStream.skip(1).listen(settings.setPitch))
      ..add(handler.fadeStream.skip(1).listen(settings.setFade))
      ..add(
        handler.volumeStream.skip(1).listen((volume) {
          // Saved once the slider rests, not at every step of a drag.
          volumeSave?.cancel();
          volumeSave = Timer(
            const Duration(milliseconds: 400),
            () => settings.setVolume(volume),
          );
        }),
      )
      ..add(handler.currentSongStream.listen((_) => saveNow()))
      ..add(
        handler.playerStateStream
            .map((state) => state.playing)
            .distinct()
            .listen((_) => saveNow()),
      );
    // Save the position every few seconds while playing.
    timer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (handler.playing) saveNow();
    });
  }

  restoreThenTrack();

  ref.onDispose(() {
    disposed = true;
    timer?.cancel();
    volumeSave?.cancel();
    for (final subscription in subscriptions) {
      subscription.cancel();
    }
  });
});

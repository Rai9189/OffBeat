import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'database_provider.dart';
import 'library_provider.dart';
import 'player_provider.dart';
import 'trash_provider.dart';

/// Remembers the last song, its position, shuffle and repeat, and restores
/// them when the app starts. Speed and pitch: song_sound_provider.dart. Watch it once (HomeScreen does).
final playbackMemoryProvider = Provider<void>((ref) {
  final handler = ref.watch(audioHandlerProvider);
  final settings = ref.watch(settingsRepositoryProvider);
  final songRepo = ref.watch(songRepositoryProvider);
  final trashRepo = ref.watch(trashRepositoryProvider);
  final subscriptions = <StreamSubscription<Object?>>[];
  Timer? timer;
  Timer? volumeSave;
  Timer? seekSave;
  var disposed = false;

  Future<void> saveNow() async {
    final song = handler.currentSong;
    if (song != null) await settings.setLastPlayed(song.path, handler.position);
  }

  Future<void> restoreThenTrack() async {
    final shuffle = await settings.getShuffle();
    final repeat = await settings.getRepeatMode();
    final fade = await settings.getFade();
    final volume = await settings.getVolume();
    final lastPath = await settings.getLastSongPath();
    final lastPosition = await settings.getLastPosition();
    // Stopped in the middle of a delete, the app left songs in the library
    // whose files are in the Trash; the next scan takes them out.
    final trashed = {
      for (final trashed in await trashRepo.getAll()) trashed.song.path,
    };
    // The queue comes back as the library, so hidden songs stay out of it.
    final songs = [
      for (final song in visibleSongs(
        await songRepo.getAll(),
        await settings.getHiddenSongs(),
        await settings.getHiddenFolders(),
      ))
        if (!trashed.contains(song.path) || await File(song.path).exists())
          song,
    ];
    if (disposed) return;

    // Before the song: a broken one can take long, or never load.
    await handler.setPlayerRepeatMode(repeat);
    handler.setFade(fade);
    await handler.setVolume(volume);

    // Only restore when nothing was started in the meantime.
    final index = songs.indexWhere((s) => s.path == lastPath);
    if (handler.currentSong == null && index >= 0) {
      try {
        await handler
            .loadQueue(songs, index, position: lastPosition)
            .timeout(const Duration(seconds: 10));
      } catch (_) {
        // The file may be gone or broken; just start fresh.
      }
    }
    await handler.setShuffle(shuffle);
    if (disposed) return;

    // From now on, save changes.
    subscriptions
      ..add(handler.shuffleStream.skip(1).listen(settings.setShuffle))
      ..add(handler.repeatModeStream.skip(1).listen(settings.setRepeatMode))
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
    // A jump is saved once it settles (arrow keys repeat), so closing the
    // app right after one doesn't put the song back where it was.
    subscriptions.add(
      handler.seekStream.listen((_) {
        seekSave?.cancel();
        seekSave = Timer(const Duration(milliseconds: 500), saveNow);
      }),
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
    seekSave?.cancel();
    for (final subscription in subscriptions) {
      subscription.cancel();
    }
  });
});

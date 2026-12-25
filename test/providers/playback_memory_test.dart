import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/models/song.dart';
import 'package:offbeat/providers/database_provider.dart';
import 'package:offbeat/providers/playback_memory_provider.dart';
import 'package:offbeat/providers/player_provider.dart';
import 'package:offbeat/providers/trash_provider.dart';
import 'package:offbeat/services/audio_handler.dart';
import 'package:offbeat/services/storage/database.dart';
import 'package:path/path.dart' as p;

/// A player whose last song never loads, as a broken file on Windows.
class _StuckPlayer implements OffBeatAudioHandler {
  final loading = Completer<List<Song>>();
  double? newVolume;
  Duration? newFade;

  @override
  Song? get currentSong => null;

  @override
  Future<void> loadQueue(
    List<Song> songs,
    int index, {
    Duration position = Duration.zero,
  }) {
    loading.complete(songs);
    return Completer<void>().future;
  }

  @override
  Future<void> setVolume(double volume) async => newVolume = volume;

  @override
  void setFade(Duration fade) => newFade = fade;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      invocation.memberName == #setPlayerRepeatMode
      ? Future<void>.value()
      : super.noSuchMethod(invocation);
}

void main() {
  test('a last song that never loads leaves the volume as it was', () async {
    final db = AppDatabase(NativeDatabase.memory());
    final player = _StuckPlayer();
    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        audioHandlerProvider.overrideWithValue(player),
      ],
    );
    addTearDown(db.close);
    addTearDown(container.dispose);
    await container.read(songRepositoryProvider).sync([
      const Song(path: '/broken.mp3', title: 'Broken'),
    ]);
    final settings = container.read(settingsRepositoryProvider);
    await settings.setLastPlayed('/broken.mp3', Duration.zero);
    await settings.setVolume(0.3);
    await settings.setFade(const Duration(seconds: 4));

    container.read(playbackMemoryProvider);
    await player.loading.future;
    expect(player.newVolume, 0.3);
    expect(player.newFade, const Duration(seconds: 4));
  });

  test('songs a stopped delete left in the library stay out of the queue, '
      'those still in their place come back', () async {
    final temp = await Directory.systemTemp.createTemp('ob-memory');
    final db = AppDatabase(NativeDatabase.memory());
    final player = _StuckPlayer();
    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        audioHandlerProvider.overrideWithValue(player),
      ],
    );
    addTearDown(() => temp.delete(recursive: true));
    addTearDown(db.close);
    addTearDown(container.dispose);
    String path(String name) => p.join(temp.path, name);
    await File(path('last.mp3')).writeAsString('sound');
    await File(path('noted.mp3')).writeAsString('sound');
    await container.read(songRepositoryProvider).sync([
      for (final name in ['last', 'noted', 'moved', 'elsewhere'])
        Song(path: path('$name.mp3'), title: name),
    ]);
    // Stopped between noting a song and moving it, and right after moving.
    final trash = container.read(trashRepositoryProvider);
    await trash.add(path('noted.mp3'));
    await trash.add(path('moved.mp3'));
    await container
        .read(settingsRepositoryProvider)
        .setLastPlayed(path('last.mp3'), Duration.zero);

    container.read(playbackMemoryProvider);
    final queue = await player.loading.future;
    // One whose file is missing but wasn't deleted here (a drive that is
    // off) stays, as before.
    expect(
      queue.map((s) => s.title),
      unorderedEquals(['last', 'noted', 'elsewhere']),
    );
  });
}

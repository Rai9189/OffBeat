import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/models/song.dart';
import 'package:offbeat/providers/database_provider.dart';
import 'package:offbeat/providers/library_provider.dart';
import 'package:offbeat/services/storage/database.dart';

void main() {
  test('songs in a hidden folder leave the library and come back', () async {
    final db = AppDatabase(NativeDatabase.memory());
    final container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );
    addTearDown(() async {
      container.dispose();
      await db.close();
    });

    await container.read(songRepositoryProvider).sync([
      Song.fromPath('/music/a.mp3'),
      Song.fromPath('/music/b.mp3'),
      Song.fromPath('/ringtones/ring.mp3'),
    ]);
    container.listen(songsProvider, (_, _) {});
    await container.read(allSongsProvider.future);

    List<String> library() =>
        container.read(songsProvider).value!.map((s) => s.path).toList();

    expect(container.read(songFoldersProvider), {'/music': 2, '/ringtones': 1});
    expect(library(), hasLength(3));

    await container.read(hiddenFoldersProvider.notifier).toggle('/ringtones');
    expect(library(), isNot(contains('/ringtones/ring.mp3')));
    expect(library(), hasLength(2));
    expect(
      await container.read(settingsRepositoryProvider).getHiddenFolders(),
      {'/ringtones'},
    );

    await container.read(hiddenFoldersProvider.notifier).toggle('/ringtones');
    expect(library(), hasLength(3));
  });

  test('hidden songs leave the library and come back', () async {
    final db = AppDatabase(NativeDatabase.memory());
    final container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );
    addTearDown(() async {
      container.dispose();
      await db.close();
    });

    await container.read(songRepositoryProvider).sync([
      Song.fromPath('/music/a.mp3'),
      Song.fromPath('/music/b.mp3'),
    ]);
    container.listen(songsProvider, (_, _) {});
    await container.read(allSongsProvider.future);

    List<String> library() =>
        container.read(songsProvider).value!.map((s) => s.path).toList();

    final hidden = container.read(hiddenSongsProvider.notifier);
    await hidden.hide(['/music/a.mp3']);
    expect(library(), ['/music/b.mp3']);
    expect(await container.read(settingsRepositoryProvider).getHiddenSongs(), {
      '/music/a.mp3',
    });

    await hidden.show(['/music/a.mp3']);
    expect(library(), hasLength(2));
  });
}

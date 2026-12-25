import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/models/song.dart';
import 'package:offbeat/providers/database_provider.dart';
import 'package:offbeat/providers/library_provider.dart';
import 'package:offbeat/providers/player_provider.dart';
import 'package:offbeat/providers/trash_provider.dart';
import 'package:offbeat/services/audio_handler.dart';
import 'package:offbeat/services/storage/database.dart';
import 'package:offbeat/services/trash_files.dart';
import 'package:path/path.dart' as p;

class _Player implements OffBeatAudioHandler {
  final removed = <String>{};

  @override
  Future<void> removeSongs(Set<String> paths) async => removed.addAll(paths);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory temp;
  late AppDatabase db;
  late ProviderContainer container;
  late _Player player;

  Trash trash() => container.read(trashProvider);
  Future<List<Song>> library() =>
      container.read(songRepositoryProvider).getAll();
  Future<List<int>> ids() async => [
    for (final t in await container.read(trashRepositoryProvider).getAll())
      t.id,
  ];

  /// A made-up song file in the library.
  Future<Song> song(String name) async {
    final file = File(p.join(temp.path, 'music', name));
    await file.create(recursive: true);
    await file.writeAsString('sound of $name');
    return Song(
      path: file.path,
      title: name,
      artist: 'Artist',
      size: await file.length(),
      duration: Duration(seconds: name.hashCode % 500),
    );
  }

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('ob-trash');
    db = AppDatabase(NativeDatabase.memory());
    player = _Player();
    container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        audioHandlerProvider.overrideWithValue(player),
        trashFilesProvider.overrideWith(
          (ref) => TrashFiles(p.join(temp.path, 'trash')),
        ),
      ],
    );
  });
  tearDown(() async {
    container.dispose();
    await db.close();
    await temp.delete(recursive: true);
  });

  test(
    'a song comes back with its favorite, plays and playlist place',
    () async {
      final songs = [
        for (final name in ['a.mp3', 'b.mp3', 'c.mp3']) await song(name),
      ];
      final repo = container.read(songRepositoryProvider);
      await repo.sync(songs, now: DateTime(2026, 1, 2));
      final b = songs[1].path;
      await repo.setFavorite(b, true);
      await repo.addPlay(b, at: DateTime(2026, 5, 1));
      await repo.addPlay(b, at: DateTime(2026, 5, 2));
      final lists = container.read(playlistRepositoryProvider);
      final mix = await lists.create('Mix');
      final gone = await lists.create('Gone');
      for (final s in songs) {
        await lists.addSong(mix, s.path);
      }
      await lists.addSong(gone, b);

      final (ids: moved, :failed) = await trash().put([songs[1]]);
      expect(failed, 0);
      expect(player.removed, {b});
      expect(await library(), hasLength(2));
      expect(File(b).existsSync(), isFalse);
      expect(await lists.watchSongs(mix).first, hasLength(2));

      // The playlist changes meanwhile, so its old place is taken.
      await lists.reorder(mix, [songs[2].path, songs[0].path]);
      await lists.delete(gone);
      expect(await trash().restore(moved), 0);

      final back = (await library()).singleWhere((s) => s.path == b);
      expect(back.isFavorite, isTrue);
      expect(back.playCount, 2);
      expect(back.addedAt, DateTime(2026, 1, 2));
      expect(await File(b).readAsString(), 'sound of b.mp3');
      expect(await repo.watchRecentlyPlayed().first, [b]);
      expect(
        [for (final s in await lists.watchSongs(mix).first) s.title],
        ['c.mp3', 'b.mp3', 'a.mp3'],
      );
      expect(await ids(), isEmpty);
    },
  );

  test('many songs of a playlist come back in order', () async {
    final songs = [for (var i = 0; i < 9; i++) await song('$i.mp3')];
    await container.read(songRepositoryProvider).sync(songs);
    final lists = container.read(playlistRepositoryProvider);
    final mix = await lists.create('Mix');
    for (final s in songs) {
      await lists.addSong(mix, s.path);
    }
    final (ids: moved, failed: _) = await trash().put([
      songs[7],
      songs[2],
      songs[3],
      songs[0],
    ]);
    await trash().restore(moved);
    expect(
      [for (final s in await lists.watchSongs(mix).first) s.title],
      [for (var i = 0; i < 9; i++) '$i.mp3'],
    );
  });

  test('a scan while it waits, or right after, changes nothing', () async {
    final a = await song('a.mp3'), b = await song('b.mp3');
    final repo = container.read(songRepositoryProvider);
    await repo.sync([a, b]);
    await repo.setFavorite(b.path, true);
    final (ids: moved, failed: _) = await trash().put([b]);
    await repo.sync([a]);
    expect(await ids(), moved);

    // The file is back and found by a scan before the restore is saved.
    await repo.sync([a, b]);
    expect(await trash().restore(moved), 0);
    expect(
      (await library()).singleWhere((s) => s.path == b.path).isFavorite,
      isTrue,
    );
  });

  test('another file took the name: both stay', () async {
    final a = await song('a.mp3');
    await container.read(songRepositoryProvider).sync([a]);
    final (ids: moved, failed: _) = await trash().put([a]);
    await File(a.path).writeAsString('another');
    expect(await trash().restore(moved), 0);
    expect(await File(a.path).readAsString(), 'another');
    final beside = p.join(p.dirname(a.path), 'a (2).mp3');
    expect(await File(beside).readAsString(), 'sound of a.mp3');
    expect((await library()).single.path, beside);
  });

  test('its folder is gone: it is made again', () async {
    final a = await song('a.mp3');
    await container.read(songRepositoryProvider).sync([a]);
    final (ids: moved, failed: _) = await trash().put([a]);
    await Directory(p.dirname(a.path)).delete(recursive: true);
    expect(await trash().restore(moved), 0);
    expect(File(a.path).existsSync(), isTrue);
  });

  test('a hidden song comes back hidden', () async {
    final a = await song('a.mp3');
    await container.read(songRepositoryProvider).sync([a]);
    // Loaded, as in an app that has been open for a moment.
    container.read(hiddenSongsProvider);
    await pumpEventQueue();
    await container.read(hiddenSongsProvider.notifier).hide([a.path]);
    final (ids: moved, failed: _) = await trash().put([a]);
    expect(container.read(hiddenSongsProvider), isEmpty);
    await trash().restore(moved);
    expect(container.read(hiddenSongsProvider), {a.path});
  });

  test('a locked file stays in the library, a lost one leaves it', () async {
    final a = await song('a.mp3'), b = await song('b.mp3');
    await container.read(songRepositoryProvider).sync([a, b]);
    await File(b.path).delete();
    final lock = await Process.start(
      'powershell.exe',
      [
        '-NoProfile',
        '-Command',
        r"$f=[IO.File]::Open($env:OB_LOCK,'Open','Read','None');"
            "'locked'; Start-Sleep 60",
      ],
      environment: {'OB_LOCK': a.path},
    );
    await lock.stdout.first;
    final (ids: moved, :failed) = await trash().put([a, b]);
    lock.kill();
    await lock.exitCode;
    expect(failed, 1);
    expect(moved, isEmpty);
    expect((await library()).single.path, a.path);
    expect(File(a.path).existsSync(), isTrue);
    expect(await ids(), isEmpty);
  }, skip: !Platform.isWindows);

  test('songs go for good after 30 days, not before', () async {
    final a = await song('a.mp3');
    await container.read(songRepositoryProvider).sync([a]);
    final (ids: moved, failed: _) = await trash().put([a]);
    final file = File(p.join(temp.path, 'trash', '${moved.single}.trash'));
    final now = DateTime.now();
    await trash().sweep(now: now.add(const Duration(days: 29)));
    expect(file.existsSync(), isTrue);
    await trash().sweep(now: now.add(const Duration(days: 30, minutes: 1)));
    expect(file.existsSync(), isFalse);
    expect(await ids(), isEmpty);
  });

  test('a missing Trash folder does not make it forget the songs', () async {
    final a = await song('a.mp3');
    await container.read(songRepositoryProvider).sync([a]);
    await trash().put([a]);
    final folder = Directory(p.join(temp.path, 'trash'));
    final away = await folder.rename(p.join(temp.path, 'unplugged'));
    await trash().sweep();
    expect(await ids(), hasLength(1));
    expect(await trash().restore(await ids()), 1);
    await away.rename(folder.path);
    expect(await trash().restore(await ids()), 0);
  });

  test('deleting now and emptying', () async {
    final songs = [for (var i = 0; i < 5; i++) await song('$i.mp3')];
    await container.read(songRepositoryProvider).sync(songs);
    final (ids: moved, failed: _) = await trash().put(songs);
    expect(await trash().remove([moved.first]), 0);
    expect(await ids(), hasLength(4));
    await trash().remove(await ids());
    expect(await ids(), isEmpty);
    expect(Directory(p.join(temp.path, 'trash')).listSync(), isEmpty);
    expect(await library(), isEmpty);
  });
}

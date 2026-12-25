import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/song.dart';
import '../services/audio_permission.dart';
import '../services/library_scanner.dart';
import '../services/storage/trash_repository.dart';
import '../services/trash_files.dart';
import 'database_provider.dart';
import 'library_provider.dart';
import 'player_provider.dart';
import 'song_editor_provider.dart';

/// How long a deleted song can come back.
const trashDays = 30;

final trashRepositoryProvider = Provider(
  (ref) => TrashRepository(ref.watch(databaseProvider)),
);

/// Where the files wait. On Android the app's folder on the shared storage:
/// room for whole songs, and left out of other players.
final trashFilesProvider = FutureProvider<TrashFiles>((ref) async {
  final shared = Platform.isAndroid
      ? await getExternalStorageDirectory()
      : null;
  final base = shared ?? await getApplicationSupportDirectory();
  return TrashFiles(p.join(base.path, 'trash'));
});

/// The songs in the Trash, last deleted first.
final trashedSongsProvider = StreamProvider<List<TrashedSong>>(
  (ref) => ref.watch(trashRepositoryProvider).watchAll(),
);

/// Days until [song] is deleted for good, at least 0.
int trashDaysLeft(TrashedSong song, DateTime now) =>
    (trashDays - now.difference(song.deletedAt).inDays).clamp(0, trashDays);

final trashProvider = Provider(Trash.new);

/// Empties what is past its time, when the app opens and comes back. Watch
/// it once (BackgroundWork does).
final trashSweepProvider = Provider<void>((ref) {
  void sweep() => unawaited(
    ref.read(trashProvider).sweep().catchError((Object error) {
      debugPrint('Trash: $error');
    }),
  );
  final lifecycle = AppLifecycleListener(onRestart: sweep);
  ref.onDispose(lifecycle.dispose);
  sweep();
});

/// Moves songs into the Trash and back.
class Trash {
  Trash(this._ref);

  final Ref _ref;

  /// One thing at a time: a sweep mustn't meet a delete halfway.
  Future<void> _last = Future.value();

  Future<T> _inTurn<T>(Future<T> Function() action) {
    final turn = _last.then((_) => action());
    _last = turn.then((_) {}, onError: (_) {});
    return turn;
  }

  TrashRepository get _repo => _ref.read(trashRepositoryProvider);
  Future<TrashFiles> get _files => _ref.read(trashFilesProvider.future);

  /// Moves [songs] into the Trash, out of the library, playlists and queue.
  /// Returns the Trash's ids, to undo it, and how many couldn't be moved.
  Future<({List<int> ids, int failed})> put(List<Song> songs) =>
      _inTurn(() async {
        if (!await requestWriteAccess()) throw const WriteAccessDenied();
        final files = await _files;
        final hidden = _ref.read(hiddenSongsProvider);
        final ids = <int>[];
        final gone = <String>{};
        for (final song in songs) {
          final path = song.path;
          // Noted first: were the app to stop in between, nothing is lost.
          final id = await _repo.add(path, hidden: hidden.contains(path));
          if (id == null) continue;
          try {
            await files.put(id, path);
            ids.add(id);
            gone.add(path);
          } on FileSystemException catch (error) {
            debugPrint('Trash: $error');
            await _repo.remove(id);
            // Its file was gone already: only the library's row is left.
            if (!await File(path).exists()) gone.add(path);
          }
        }
        await _ref.read(audioHandlerProvider).removeSongs(gone);
        await _ref.read(songRepositoryProvider).delete(gone);
        await _ref.read(hiddenSongsProvider.notifier).show(gone);
        return (ids: ids, failed: songs.length - gone.length);
      });

  /// Puts songs back where they were. Returns how many couldn't be.
  Future<int> restore(Iterable<int> ids) => _inTurn(() async {
    if (!await requestWriteAccess()) throw const WriteAccessDenied();
    final files = await _files;
    final wanted = ids.toSet();
    var failed = 0;
    for (final trashed in await _repo.getAll()) {
      if (!wanted.contains(trashed.id)) continue;
      final from = trashed.song.path;
      final String path;
      try {
        path = await files.takeBack(trashed.id, from);
      } on FileSystemException catch (error) {
        debugPrint('Trash: $error');
        failed++;
        continue;
      }
      await _repo.restore(trashed.id, path);
      if (path != from) await moveSongSettings(_ref, from, path);
      if (trashed.hidden) {
        await _ref.read(hiddenSongsProvider.notifier).hide([path]);
      }
      await _readCover(trashed.song, path);
    }
    return failed;
  });

  /// The cover's picture may have been cleaned up meanwhile.
  Future<void> _readCover(Song song, String path) async {
    final cover = song.coverPath;
    if (cover == null || await File(cover).exists()) return;
    final coverDir = await coverCacheDir();
    await _ref.read(songRepositoryProvider).update(await _read(path, coverDir));
  }

  // Static: a closure made in a method would take this (and its Ref) along.
  static Future<Song> _read(String path, String coverDir) =>
      Isolate.run(() => LibraryScanner.readSong(path, coverDir: coverDir));

  /// Deletes songs for good. Returns how many couldn't be.
  Future<int> remove(Iterable<int> ids) => _inTurn(() => _remove(ids.toList()));

  Future<int> _remove(List<int> ids) async {
    final files = await _files;
    var failed = 0;
    for (final id in ids) {
      try {
        await files.remove(id);
        await _repo.remove(id);
      } on FileSystemException catch (error) {
        debugPrint('Trash: $error');
        failed++;
      }
    }
    return failed;
  }

  /// Deletes the songs whose time is over, and rows that a stop halfway
  /// left without a file.
  Future<void> sweep({DateTime? now}) => _inTurn(() async {
    final files = await _files;
    final time = now ?? DateTime.now();
    // Without the folder the storage isn't there now, not the songs gone.
    final here = await Directory(files.folder).exists();
    await _remove([
      for (final song in await _repo.getAll())
        if (trashDaysLeft(song, time) == 0 ||
            (here && !await files.fileOf(song.id).exists()))
          song.id,
    ]);
  });
}

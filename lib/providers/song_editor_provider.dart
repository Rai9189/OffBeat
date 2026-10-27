import 'dart:io';
import 'dart:isolate';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../models/song.dart';
import '../services/audio_permission.dart';
import '../services/library_scanner.dart';
import '../services/tag_writer.dart';
import 'database_provider.dart';
import 'library_provider.dart';
import 'player_provider.dart';

/// Thrown when the user didn't allow OffBeat to change files.
class WriteAccessDenied implements Exception {
  const WriteAccessDenied();

  @override
  String toString() => 'Allow "All files access" for OffBeat to change files';
}

final songEditorProvider = Provider(SongEditor.new);

/// Changes and deletes song files, and keeps the library in step.
class SongEditor {
  SongEditor(this._ref);

  final Ref _ref;

  /// Writes [tags] (and a new [cover]) into the song's file, renames it to
  /// [fileName] (without extension) when that differs, and refreshes the
  /// library. When the lyrics came from [lrcPath], they are saved there
  /// instead of inside the file. Returns the updated song.
  Future<Song> save(
    Song song,
    SongTags tags, {
    CoverChange? cover,
    String? fileName,
    String? lrcPath,
  }) async {
    if (!await requestWriteAccess()) throw const WriteAccessDenied();

    final oldPath = song.path;
    final newPath = fileName == null
        ? oldPath
        : p.join(p.dirname(oldPath), '$fileName${p.extension(oldPath)}');
    if (newPath != oldPath && await File(newPath).exists()) {
      throw FileSystemException(
        'A file with this name already exists',
        newPath,
      );
    }

    if (lrcPath != null) {
      await File(lrcPath).writeAsString(tags.lyrics ?? '');
    }
    final fileTags = lrcPath == null
        ? tags
        : _withoutLyricsChange(tags, oldPath);
    await _writeTags(oldPath, fileTags, cover);

    if (newPath != oldPath) {
      await File(oldPath).rename(newPath);
      if (lrcPath != null) {
        await File(lrcPath)
            .rename(p.setExtension(newPath, p.extension(lrcPath)));
      }
      final hidden = _ref.read(hiddenSongsProvider);
      if (hidden.contains(oldPath)) {
        final notifier = _ref.read(hiddenSongsProvider.notifier);
        await notifier.show([oldPath]);
        await notifier.hide([newPath]);
      }
    }

    final coverDir = await coverCacheDir();
    final fresh = await _reread(oldPath, newPath, coverDir);
    await _ref.read(songRepositoryProvider).update(fresh, oldPath: oldPath);
    // Now Playing and the queue show the queued copy, not the library's.
    await _ref.read(audioHandlerProvider).replaceSong(oldPath, fresh);
    _ref
      ..invalidate(lyricsProvider(oldPath))
      ..invalidate(lyricsProvider(newPath));
    return fresh;
  }

  /// Deletes the files of [songs] from the device and removes them from the
  /// library, playlists and queue. Returns how many could not be deleted.
  Future<int> delete(List<Song> songs) async {
    if (!await requestWriteAccess()) throw const WriteAccessDenied();

    final deleted = <String>{};
    for (final song in songs) {
      final file = File(song.path);
      try {
        await file.delete();
        deleted.add(song.path);
      } on FileSystemException {
        if (!await file.exists()) deleted.add(song.path);
      }
    }
    await _ref.read(audioHandlerProvider).removeSongs(deleted);
    await _ref.read(songRepositoryProvider).delete(deleted);
    await _ref.read(hiddenSongsProvider.notifier).show(deleted);
    return songs.length - deleted.length;
  }

  // The isolate work lives in static methods: a closure made in an instance
  // method would capture `this` (and its Ref), which can't be sent to an
  // isolate.
  static Future<void> _writeTags(
    String path,
    SongTags tags,
    CoverChange? cover,
  ) => Isolate.run(() => writeTags(path, tags, cover: cover));

  /// Reads the song again after an edit, with its new cover.
  static Future<Song> _reread(
    String oldPath,
    String newPath,
    String coverDir,
  ) => Isolate.run(() {
    LibraryScanner.forgetCover(coverDir, oldPath);
    return LibraryScanner.readSong(newPath, coverDir: coverDir);
  });

  /// [tags] with the lyrics that are already inside the file at [path],
  /// for when the edited lyrics go to an .lrc file instead.
  static SongTags _withoutLyricsChange(SongTags tags, String path) => SongTags(
    title: tags.title,
    artist: tags.artist,
    album: tags.album,
    albumArtist: tags.albumArtist,
    genre: tags.genre,
    year: tags.year,
    track: tags.track,
    disc: tags.disc,
    lyrics: readTags(path).lyrics,
  );
}

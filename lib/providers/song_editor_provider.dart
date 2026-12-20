import 'dart:io';
import 'dart:isolate';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/utils/friendly_error.dart';
import '../models/song.dart';
import '../services/audio_permission.dart';
import '../services/cover_search.dart';
import '../services/karaoke.dart';
import '../services/library_scanner.dart';
import '../services/tag_writer.dart';
import 'database_provider.dart';
import 'library_provider.dart';
import 'player_provider.dart';

/// Thrown when the user didn't allow OffBeat to change files.
class WriteAccessDenied implements Exception, UserFacingError {
  const WriteAccessDenied();

  @override
  String get message => 'Allow "All files access" for OffBeat to change files.';

  @override
  String toString() => message;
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
    // The karaoke and natural vocals files are named after the file as it
    // was; the sound stays the same, so they go on under the new name.
    final oldKey = await KaraokeFiles.keyOf(oldPath).catchError((_) => '');
    // M4A saved as ".mp3" by a downloader: its audio goes into a plain .m4a
    // first, which takes tags, and the file is named for what it is.
    // Android (Remux.kt) and Windows (windows/runner/remux.cpp) can.
    final remux =
        (Platform.isAndroid || Platform.isWindows) &&
        await _isM4aNamedMp3(oldPath);
    final newPath = p.join(
      p.dirname(oldPath),
      '${fileName ?? p.basenameWithoutExtension(oldPath)}'
      '${remux ? '.m4a' : p.extension(oldPath)}',
    );
    if (newPath != oldPath && await File(newPath).exists()) {
      throw FileSystemException(
        'A file with this name already exists',
        newPath,
      );
    }
    // Tags go into this file: the song, or the .m4a copy until it replaces
    // the song once all went well.
    final target = remux
        ? p.join(
            p.dirname(oldPath),
            '.offbeat-${DateTime.now().millisecondsSinceEpoch}.m4a',
          )
        : oldPath;
    // Windows: the player lets go of the file while it's rewritten.
    final fresh = await _ref.read(audioHandlerProvider).withFileReleased(
      oldPath,
      () async {
        if (remux) {
          await _toM4a(oldPath, target);
          // The remux copies only the audio; the cover in the old file's tag
          // goes along unless a new one was picked.
          // ponytail: covers kept only in the M4A's own tag (no ID3 in front)
          // are still lost; read them with the M4A reader if that shows up.
          if (cover == null) {
            final old = await _readCover(oldPath);
            if (old != null) cover = CoverChange.image(old, imageMimeType(old));
          }
        }
        try {
          await _writeAll(oldPath, target, tags, cover, lrcPath);
        } catch (_) {
          if (remux) await File(target).delete();
          rethrow;
        }
        final lyricsFile =
            lrcPath ??
            (!canWriteTags(target) && (tags.lyrics?.trim().isNotEmpty ?? false)
                ? p.setExtension(oldPath, '.lrc')
                : null);

        if (remux) {
          await File(target).rename(newPath);
          await File(oldPath).delete();
        } else if (newPath != oldPath) {
          await File(oldPath).rename(newPath);
        }
        if (newPath != oldPath) {
          if (lyricsFile != null) {
            await File(lyricsFile)
                .rename(p.setExtension(newPath, p.extension(lyricsFile)));
          }
          await moveSongSettings(_ref, oldPath, newPath);
        }

        final coverDir = await coverCacheDir();
        var fresh = await _reread(oldPath, newPath, coverDir);
        if (cover != null) fresh = await _renameCover(fresh, song.coverPath);
        return fresh;
      },
    );
    await _ref.read(songRepositoryProvider).update(fresh, oldPath: oldPath);
    await _carryOverSoundFiles(oldKey, fresh.path);
    // Now Playing and the queue show the queued copy, not the library's.
    await _ref.read(audioHandlerProvider).replaceSong(oldPath, fresh);
    _ref
      ..invalidate(lyricsProvider(oldPath))
      ..invalidate(lyricsProvider(newPath));
    return fresh;
  }

  /// Moves the song's karaoke and natural vocals files from [oldKey] to the
  /// key of the file at [path] now. Never fails the save over them.
  static Future<void> _carryOverSoundFiles(String oldKey, String path) async {
    try {
      final key = await KaraokeFiles.keyOf(path);
      final support = (await getApplicationSupportDirectory()).path;
      final cache = (await getApplicationCacheDirectory()).path;
      for (final dir in [
        p.join(support, 'karaoke'),
        p.join(cache, 'natural_vocals'),
      ]) {
        await KaraokeFiles.carryOver(Directory(dir), oldKey, key);
      }
    } catch (_) {
      // They are made again when needed.
    }
  }

  /// Replaces only the lyrics of [song], where they are kept: [lrcPath]
  /// when they came from an .lrc file, else inside the song file. The other
  /// tags stay as they are (as Edit song shows them).
  Future<Song> saveLyrics(Song song, String lyrics, {String? lrcPath}) async {
    final path = song.path;
    final tags = await Isolate.run(() => readTags(path));
    return save(
      song,
      SongTags(
        title: tags.title ?? song.title,
        version: tags.version,
        artist:
            tags.artist ??
            (song.artist == Song.unknownArtist ? null : song.artist),
        featuring: tags.featuring,
        album: tags.album ?? song.album,
        albumArtist: tags.albumArtist,
        genre: tags.genre,
        year: tags.year,
        track: tags.track,
        disc: tags.disc,
        lyrics: lyrics,
      ),
      lrcPath: lrcPath,
    );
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
  /// Gives a changed cover a file name of its own. Pictures on screen (and
  /// the colors taken from them) are kept by file name, so under the old
  /// name they would go on showing the old cover. The previous renamed
  /// cover, if any, is deleted.
  static Future<Song> _renameCover(Song fresh, String? previous) async {
    final current = fresh.coverPath;
    if (previous != null && previous != current) {
      try {
        await File(previous).delete();
      } on FileSystemException {
        // Already gone.
      }
    }
    if (current == null) return fresh;
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final renamed = p.join(
      p.dirname(current),
      '${p.basenameWithoutExtension(current)}-$stamp${p.extension(current)}',
    );
    // ponytail: a full rescan names the cover back and leaves this file
    // behind in the cache; sweep unused covers if the cache grows.
    await File(current).rename(renamed);
    return fresh.copyWith(coverPath: renamed);
  }

  /// Writes [tags] into [target]. Files whose tags can't be written (Ogg,
  /// Opus) keep their lyrics in an .lrc file beside the song at [path],
  /// as do lyrics that came from [lrcPath].
  static Future<void> _writeAll(
    String path,
    String target,
    SongTags tags,
    CoverChange? cover,
    String? lrcPath,
  ) async {
    final writable = canWriteTags(target);
    final hasLyrics = tags.lyrics?.trim().isNotEmpty ?? false;
    final lyricsFile =
        lrcPath ??
        (!writable && hasLyrics ? p.setExtension(path, '.lrc') : null);
    if (lyricsFile != null) {
      await File(lyricsFile).writeAsString(tags.lyrics ?? '');
    }
    if (writable) {
      final fileTags = lrcPath == null
          ? tags
          : _withoutLyricsChange(tags, path);
      await _writeTags(target, fileTags, cover);
    }
  }

  static Future<Uint8List?> _readCover(String path) =>
      Isolate.run(() => readCover(path));

  static Future<bool> _isM4aNamedMp3(String path) =>
      Isolate.run(() => isM4aNamedMp3(path));

  /// Copies the audio of [from] into a plain .m4a at [to] (Remux.kt on
  /// Android, windows/runner/remux.cpp on Windows).
  static Future<void> _toM4a(String from, String to) =>
      const MethodChannel('offbeat/remux')
          .invokeMethod<void>('toM4a', {'from': from, 'to': to});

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
    version: tags.version,
    artist: tags.artist,
    featuring: tags.featuring,
    album: tags.album,
    albumArtist: tags.albumArtist,
    genre: tags.genre,
    year: tags.year,
    track: tags.track,
    disc: tags.disc,
    lyrics: readTags(path).lyrics,
  );
}

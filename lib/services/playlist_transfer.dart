import 'dart:convert';

import 'package:path/path.dart' as p;

import '../models/song.dart';
import 'storage/playlist_repository.dart';

/// Result of importing a playlist file.
typedef ImportResult = ({int playlists, int songs, int missing});

/// Moves playlists between devices (phone ↔ laptop) as a JSON file.
///
/// Song paths differ per device, so songs are matched by file name first,
/// then by title + artist.
class PlaylistTransfer {
  PlaylistTransfer(this._repo);

  final PlaylistRepository _repo;

  static const format = 'offbeat-playlists';
  static const version = 1;

  Future<String> exportJson() async {
    final playlists = await _repo.watchAll().first;
    final data = <Map<String, Object?>>[];
    for (final playlist in playlists.reversed) {
      final songs = await _repo.watchSongs(playlist.id).first;
      data.add({
        'name': playlist.name,
        'songs': [
          for (final song in songs)
            {
              'file': p.basename(song.path),
              'title': song.title,
              'artist': song.artist,
            },
        ],
      });
    }
    return const JsonEncoder.withIndent('  ')
        .convert({'format': format, 'version': version, 'playlists': data});
  }

  /// Creates the playlists from [json], using songs from [library]. A
  /// playlist whose name is already here gets the missing songs added
  /// instead, so importing the same file twice doesn't double anything.
  /// Throws [FormatException] when the file is not an OffBeat export.
  Future<ImportResult> importJson(String json, List<Song> library) async {
    final Object? decoded;
    try {
      decoded = jsonDecode(json);
    } on FormatException {
      throw const FormatException('This is not an OffBeat playlist file.');
    }
    if (decoded is! Map || decoded['format'] != format) {
      throw const FormatException('This is not an OffBeat playlist file.');
    }

    final byFile = <String, Song>{
      for (final song in library) p.basename(song.path).toLowerCase(): song,
    };
    final byTags = <String, Song>{
      for (final song in library) _tagKey(song.title, song.artist): song,
    };

    final existing = <String, int>{
      for (final playlist in await _repo.watchAll().first)
        playlist.name.trim().toLowerCase(): playlist.id,
    };

    var playlistCount = 0;
    var songCount = 0;
    var missing = 0;
    for (final entry in (decoded['playlists'] as List? ?? const [])) {
      if (entry is! Map || entry['name'] is! String) continue;
      final name = entry['name'] as String;
      final id = existing[name.trim().toLowerCase()] ??= await _repo.create(
        name,
      );
      playlistCount++;

      for (final item in (entry['songs'] as List? ?? const [])) {
        if (item is! Map) continue;
        final file = (item['file'] as String?)?.toLowerCase();
        final song =
            byFile[file] ??
            byTags[_tagKey(
              item['title'] as String? ?? '',
              item['artist'] as String? ?? '',
            )];
        if (song == null) {
          missing++;
        } else if (await _repo.addSong(id, song.path)) {
          songCount++;
        }
      }
    }
    return (playlists: playlistCount, songs: songCount, missing: missing);
  }

  static String _tagKey(String title, String artist) =>
      '${title.trim().toLowerCase()}\u0000${artist.trim().toLowerCase()}';
}

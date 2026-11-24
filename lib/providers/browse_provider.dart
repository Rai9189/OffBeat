import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/song.dart';
import 'database_provider.dart';
import 'library_provider.dart';

/// Songs on one album, as the files' tags group them.
typedef Album = ({
  String name,
  String artist,
  String? coverPath,
  int? year,
  List<Song> songs,
});

/// One artist's songs.
typedef Artist = ({String name, String? coverPath, List<Song> songs});

/// How many songs a shelf on Home shows.
const _shelfSize = 20;

final _recentPathsProvider = StreamProvider<List<String>>(
  (ref) => ref.watch(songRepositoryProvider).watchRecentlyPlayed(),
);

/// Songs played lately, most recent first, each once.
final recentlyPlayedProvider = Provider<List<Song>>((ref) {
  final paths = ref.watch(_recentPathsProvider).value ?? const <String>[];
  final byPath = {
    for (final song in ref.watch(songsProvider).value ?? const <Song>[])
      song.path: song,
  };
  return [for (final path in paths) ?byPath[path]].take(_shelfSize).toList();
});

/// Songs played most, most first.
final mostPlayedProvider = Provider<List<Song>>((ref) {
  final songs = [
    for (final song in ref.watch(songsProvider).value ?? const <Song>[])
      if (song.playCount > 0) song,
  ]..sort((a, b) => b.playCount.compareTo(a.playCount));
  return songs.take(_shelfSize).toList();
});

/// Songs found by the scans, newest first.
final recentlyAddedProvider = Provider<List<Song>>((ref) {
  final songs = [...ref.watch(songsProvider).value ?? const <Song>[]]
    ..sort(
      (a, b) => (b.addedAt ?? DateTime(0)).compareTo(a.addedAt ?? DateTime(0)),
    );
  return songs.take(_shelfSize).toList();
});

final albumsProvider = Provider<List<Album>>(
  (ref) => groupAlbums(ref.watch(songsProvider).value ?? const []),
);

final artistsProvider = Provider<List<Artist>>(
  (ref) => groupArtists(ref.watch(songsProvider).value ?? const []),
);

/// Songs with an album tag, grouped by album name (ignoring case), A to Z.
/// An album whose songs name different artists is by "Various artists".
/// Songs keep file order, which is usually track order ("01 - …").
List<Album> groupAlbums(List<Song> songs) {
  final groups = <String, List<Song>>{};
  for (final song in songs) {
    final name = song.album?.trim();
    if (name == null || name.isEmpty) continue;
    (groups[name.toLowerCase()] ??= []).add(song);
  }
  final albums = [
    for (final group in groups.values)
      (
        name: group.first.album!.trim(),
        artist: {for (final song in group) song.artist}.length == 1
            ? group.first.artist
            : 'Various artists',
        coverPath: group
            .firstWhere(
              (song) => song.coverPath != null,
              orElse: () => group.first,
            )
            .coverPath,
        year: group
            .firstWhere((song) => song.year != null, orElse: () => group.first)
            .year,
        songs: group..sort((a, b) => a.path.compareTo(b.path)),
      ),
  ];
  return albums
    ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
}

/// Songs grouped by their artist tag, A to Z, unknown artists left out.
List<Artist> groupArtists(List<Song> songs) {
  final groups = <String, List<Song>>{};
  for (final song in songs) {
    if (song.artist == Song.unknownArtist) continue;
    (groups[song.artist] ??= []).add(song);
  }
  final artists = [
    for (final MapEntry(key: name, value: group) in groups.entries)
      (
        name: name,
        coverPath: group
            .firstWhere(
              (song) => song.coverPath != null,
              orElse: () => group.first,
            )
            .coverPath,
        songs: group
          ..sort(
            (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
          ),
      ),
  ];
  return artists
    ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
}

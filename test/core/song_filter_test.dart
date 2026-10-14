import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/core/utils/song_filter.dart';
import 'package:offbeat/models/song.dart';

void main() {
  final songs = [
    Song(
      path: '/b',
      title: 'Bohemian Rhapsody',
      artist: 'Queen',
      addedAt: DateTime(2026, 1, 1),
    ),
    Song(
      path: '/a',
      title: 'another one',
      artist: 'Queen',
      addedAt: DateTime(2026, 3, 1),
    ),
    Song(
      path: '/c',
      title: 'Clocks',
      artist: 'Coldplay',
      addedAt: DateTime(2026, 2, 1),
    ),
  ];

  List<String> titles(List<Song> list) => [for (final s in list) s.title];

  test('sorts by title, ignoring case', () {
    expect(titles(filterAndSortSongs(songs, '', SongSort.title)), [
      'another one',
      'Bohemian Rhapsody',
      'Clocks',
    ]);
  });

  test('sorts by artist, then title', () {
    expect(titles(filterAndSortSongs(songs, '', SongSort.artist)), [
      'Clocks',
      'another one',
      'Bohemian Rhapsody',
    ]);
  });

  test('sorts newest first for recently added', () {
    expect(titles(filterAndSortSongs(songs, '', SongSort.recentlyAdded)), [
      'another one',
      'Clocks',
      'Bohemian Rhapsody',
    ]);
  });

  test('searches title and artist, ignoring case and spaces', () {
    expect(titles(filterAndSortSongs(songs, '  QUEEN ', SongSort.title)), [
      'another one',
      'Bohemian Rhapsody',
    ]);
    expect(titles(filterAndSortSongs(songs, 'clo', SongSort.title)), [
      'Clocks',
    ]);
    expect(filterAndSortSongs(songs, 'nothing', SongSort.title), isEmpty);
  });
}

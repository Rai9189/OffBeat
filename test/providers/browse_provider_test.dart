import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/models/song.dart';
import 'package:offbeat/providers/browse_provider.dart';

void main() {
  test('albums group by name ignoring case, in file order', () {
    const songs = [
      Song(path: '/x/02.mp3', title: 'B', artist: 'Ann', album: 'Blue'),
      Song(path: '/x/01.mp3', title: 'A', artist: 'Ann', album: 'blue '),
      Song(path: '/y/01.mp3', title: 'C', artist: 'Bo', album: 'Mix'),
      Song(path: '/y/02.mp3', title: 'D', artist: 'Cy', album: 'Mix'),
      Song(path: '/z.mp3', title: 'E'),
    ];
    final albums = groupAlbums(songs);

    expect([for (final a in albums) a.name], ['Blue', 'Mix']);
    expect([for (final s in albums.first.songs) s.title], ['A', 'B']);
    expect(albums.first.artist, 'Ann');
    expect(albums.last.artist, 'Various artists');
  });

  test('artists leave out unknown ones', () {
    const songs = [
      Song(path: '/a', title: 'Z', artist: 'Bo'),
      Song(path: '/b', title: 'A', artist: 'Bo'),
      Song(path: '/c', title: 'X'),
    ];
    final artists = groupArtists(songs);

    expect([for (final a in artists) a.name], ['Bo']);
    expect([for (final s in artists.single.songs) s.title], ['A', 'Z']);
  });
}

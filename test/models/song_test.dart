import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/models/song.dart';

void main() {
  test('splits "Artist - Title" names', () {
    expect(Song.splitTitle('ONE OK ROCK - The Beginning'), (
      artist: 'ONE OK ROCK',
      title: 'The Beginning',
    ));
    // Only the first dash splits; the rest stays in the title.
    expect(Song.splitTitle('Olly Murs – Up - Live'), (
      artist: 'Olly Murs',
      title: 'Up - Live',
    ));
  });

  test('leaves names without a spaced dash alone', () {
    expect(Song.splitTitle('Spider-Man Theme'), isNull);
    expect(Song.splitTitle('in another life maybe'), isNull);
    expect(Song.splitTitle(' - Intro'), isNull);
  });

  test('YouTube videos become online songs', () {
    final song = Song.youtube(
      videoId: 'Hh9yZWeTmVM',
      title: 'ONE OK ROCK - The Beginning [Official Music Video]',
      channel: 'ONE OK ROCK',
      thumbnail: 'https://img.youtube.com/vi/Hh9yZWeTmVM/mqdefault.jpg',
    );
    expect(song.isOnline, isTrue);
    expect(song.videoId, 'Hh9yZWeTmVM');
    expect(song.artist, 'ONE OK ROCK');
    expect(song.title, 'The Beginning [Official Music Video]');
    expect(const Song(path: '/m/a.mp3', title: 'a').isOnline, isFalse);
  });

  test('tidies YouTube " - Topic" names and repeated albums', () {
    expect(Song.tidyName('Rin - Topic'), 'Rin');
    expect(Song.tidyName('Topic'), 'Topic');
    const song = Song(
      path: '/a',
      title: 'Flashback',
      artist: 'Rin',
      album: 'rin',
    );
    expect(song.details, 'Rin');
    const other = Song(
      path: '/b',
      title: 'x',
      artist: 'Rin',
      album: 'Live',
      version: 'Remix',
    );
    expect(other.details, 'Remix · Rin · Live');
  });
}

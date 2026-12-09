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

  test('who sings along shows after the artist', () {
    const song = Song(
      path: 'a.mp3',
      title: 'On The Floor',
      artist: 'Jennifer Lopez',
      featuring: 'Pitbull',
      version: 'Remix',
    );
    expect(song.artistLine, 'Jennifer Lopez ft. Pitbull');
    expect(song.details, 'Remix · Jennifer Lopez ft. Pitbull');
    expect(song.artist, 'Jennifer Lopez');
  });
}

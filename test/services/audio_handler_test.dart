import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/models/song.dart';
import 'package:offbeat/services/audio_handler.dart';

void main() {
  group('songInPlayOrder', () {
    test('follows the shuffled order, not the queue order', () {
      const order = [2, 0, 3, 1];
      expect(songInPlayOrder(order, 0, 1), 3);
      expect(songInPlayOrder(order, 0, -1), 2);
    });

    test('nothing past either end or without a song', () {
      const order = [0, 1, 2];
      expect(songInPlayOrder(order, 2, 1), isNull);
      expect(songInPlayOrder(order, 0, -1), isNull);
      expect(songInPlayOrder(order, null, 1), isNull);
      expect(songInPlayOrder(const [], 0, 1), isNull);
    });
  });

  group('restartsOnPrevious', () {
    test('goes to the previous song in the first 3 seconds', () {
      expect(restartsOnPrevious(Duration.zero), isFalse);
      expect(restartsOnPrevious(const Duration(seconds: 2)), isFalse);
      expect(restartsOnPrevious(const Duration(seconds: 3)), isFalse);
    });

    test('restarts the current song after 3 seconds', () {
      expect(restartsOnPrevious(const Duration(milliseconds: 3001)), isTrue);
      expect(restartsOnPrevious(const Duration(minutes: 2)), isTrue);
    });
  });

  group('shuffle order', () {
    final songs = [
      for (final n in 'abcdef'.split('')) Song.fromPath('/$n.mp3'),
    ];

    test('the chosen song comes first, the rest keep every song once', () {
      final shuffled = shuffledFrom(songs, 3, Random(1));
      expect(shuffled.first, songs[3]);
      expect(shuffled.toSet(), songs.toSet());
      expect(shuffled, hasLength(songs.length));
    });

    test('switching shuffle off restores the original order', () {
      final shuffled = shuffledFrom(songs, 2, Random(7));
      expect(unshuffled(songs, shuffled), songs);
    });

    test('songs added while shuffled go last, removed ones stay out', () {
      final added = Song.fromPath('/new.mp3');
      final queue = [...shuffledFrom(songs, 0, Random(3))]
        ..remove(songs[4])
        ..insert(1, added);
      expect(unshuffled(songs, queue), [
        ...songs.where((s) => s != songs[4]),
        added,
      ]);
    });
  });

  test('an edited song replaces every queued copy', () {
    final a = Song.fromPath('/a.mp3');
    final b = Song.fromPath('/b.mp3');
    final edited = Song(path: '/new.mp3', title: 'New', artist: 'X');
    final queue = withReplaced([a, b, a], '/a.mp3', edited);
    expect(queue.map((s) => s.path), ['/new.mp3', '/b.mp3', '/new.mp3']);
    expect(queue.first.title, 'New');
  });

  test('fade volume rises at the start and falls at the end', () {
    const fade = Duration(seconds: 2);
    const length = Duration(seconds: 10);
    double at(int ms) => fadeVolume(Duration(milliseconds: ms), length, fade);

    expect(at(0), 0);
    expect(at(1000), 0.5);
    expect(at(5000), 1);
    expect(at(9000), 0.5);
    expect(at(10000), 0);
    expect(fadeVolume(Duration.zero, length, Duration.zero), 1);
    // A song shorter than both fades never gets to full volume.
    expect(
      fadeVolume(const Duration(seconds: 1), const Duration(seconds: 2), fade),
      0.5,
    );
  });

  test('pitch in semitones', () {
    expect(semitonesToPitch(0), 1);
    expect(semitonesToPitch(12), closeTo(2, 1e-9));
    expect(semitonesToPitch(-12), closeTo(0.5, 1e-9));
    expect(pitchToSemitones(semitonesToPitch(3)), closeTo(3, 1e-9));
  });

  test('the crossfade starts one fade before the end of long songs', () {
    const fade = Duration(seconds: 3);
    const song = Duration(minutes: 3);
    bool at(Duration position, [Duration length = song]) =>
        startsCrossfade(position, length, fade);
    expect(at(const Duration(minutes: 2, seconds: 56)), isFalse);
    expect(at(const Duration(minutes: 2, seconds: 57)), isTrue);
    // Off, unknown length, or too short to fade both ways.
    expect(
      startsCrossfade(
        const Duration(minutes: 2, seconds: 58),
        song,
        Duration.zero,
      ),
      isFalse,
    );
    expect(startsCrossfade(const Duration(seconds: 58), null, fade), isFalse);
    expect(at(const Duration(seconds: 4), const Duration(seconds: 5)), isFalse);
  });

  test(
    'a song that fails goes to the exact song after it, 3 times at most',
    () {
      expect(nextAfterError(2, 6, 0), 3);
      expect(nextAfterError(4, 6, 2), 5);
      // The last song, too many failures in a row, or no index: stop.
      expect(nextAfterError(5, 6, 0), isNull);
      expect(nextAfterError(1, 6, 3), isNull);
      expect(nextAfterError(null, 6, 0), isNull);
    },
  );

  group('entriesToSwap', () {
    test('lists entries playing the wrong file, last first', () {
      expect(entriesToSwap(['a', 'b.k', 'c', 'd'], ['a', 'b', 'c.k', 'd'], 0), [
        2,
        1,
      ]);
    });

    test('leaves the current entry out (it is swapped at its spot)', () {
      expect(entriesToSwap(['a.k', 'b'], ['a', 'b.k'], 0), [1]);
      expect(entriesToSwap(['a.k'], ['a'], null), [0]);
    });

    test('is empty when every entry plays what it should', () {
      expect(entriesToSwap(['a', 'b'], ['a', 'b'], 1), isEmpty);
    });
  });

  test('nearSongEnd: the last 10 seconds keep their file', () {
    const length = Duration(minutes: 3);
    expect(nearSongEnd(const Duration(minutes: 1), length), isFalse);
    expect(nearSongEnd(const Duration(seconds: 170), length), isFalse);
    expect(nearSongEnd(const Duration(seconds: 171), length), isTrue);
    // Length not known yet: swap.
    expect(nearSongEnd(const Duration(minutes: 1), null), isFalse);
  });
}

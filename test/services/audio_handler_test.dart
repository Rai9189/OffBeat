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

    test('songs already heard go before the current one, in heard order', () {
      final played = ['/e.mp3', '/b.mp3', '/zzz.mp3', '/c.mp3'];
      final shuffled = shuffledFrom(songs, 2, Random(5), played);
      // c is the current song; zzz isn't queued.
      expect(shuffled.take(3), [songs[4], songs[1], songs[2]]);
      expect(shuffled.toSet(), songs.toSet());
      expect(shuffled, hasLength(songs.length));
    });

    test('heard: a new round once every queued song had its turn', () {
      final queue = songs.sublist(0, 3);
      final all = [for (final s in queue) s.path];
      expect(heard(all.sublist(0, 1), all[1], queue), all.sublist(0, 2));
      expect(heard(all.sublist(0, 2), all[2], queue), [all[2]]);
      // Shuffle switched on then still has the others to play after it.
      final round = heard(all.sublist(0, 2), all[2], queue);
      final shuffled = shuffledFrom(queue, 2, Random(1), round);
      expect(shuffled.first, queue[2]);
    });

    test('heard: moves a song to the end, keeps the last 100', () {
      expect(heard(['/a', '/b', '/c'], '/a'), ['/b', '/c', '/a']);
      final many = heard([for (var i = 0; i < 100; i++) '/$i'], '/new');
      expect(many, hasLength(100));
      expect(many.first, '/1');
      expect(many.last, '/new');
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

  test(
    'onlySong: the old queue comes back only if nothing else was chosen',
    () {
      final a = Song.fromPath('/a.mp3');
      final b = Song.fromPath('/b.mp3');
      expect(onlySong([a], '/a.mp3'), isTrue);
      expect(onlySong([b], '/a.mp3'), isFalse);
      expect(onlySong([a, b], '/a.mp3'), isFalse);
      expect(onlySong([], '/a.mp3'), isFalse);
    },
  );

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

  test('hand-over: the second player moves only when it is audibly off', () {
    const ms = Duration(milliseconds: 1);
    expect(handOverOffset(ms * 5000, ms * 4995), Duration.zero);
    expect(handOverOffset(ms * 5000, ms * 5008), Duration.zero);
    expect(handOverOffset(ms * 5000, ms * 4880), ms * 120);
    expect(handOverOffset(ms * 5000, ms * 5050), ms * -50);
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

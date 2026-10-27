import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/models/song.dart';
import 'package:offbeat/services/audio_handler.dart';

void main() {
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
}

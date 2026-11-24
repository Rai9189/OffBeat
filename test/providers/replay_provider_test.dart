import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/models/song.dart';
import 'package:offbeat/providers/replay_provider.dart';

void main() {
  const a = Song(
    path: '/a',
    title: 'A',
    artist: 'Ann',
    duration: Duration(minutes: 3),
  );
  const b = Song(
    path: '/b',
    title: 'B',
    artist: 'Bo',
    duration: Duration(minutes: 4),
  );

  test('sums time and plays, and finds the top artist', () {
    final replay = buildReplay(
      label: 'November',
      plays: const [
        (path: '/a', plays: 3),
        (path: '/b', plays: 1),
        (path: '/gone', plays: 9),
      ],
      songs: const [a, b],
    )!;

    expect(replay.time, const Duration(minutes: 13));
    expect(replay.plays, 4);
    expect(replay.songCount, 2);
    expect(replay.topSongs.first, (a, 3));
    expect(replay.topArtist, ('Ann', 3));
  });

  test('nothing played gives no replay', () {
    expect(buildReplay(label: 'x', plays: const [], songs: const [a]), isNull);
  });
}

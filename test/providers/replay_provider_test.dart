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

  test('counts days, hours, weekdays, artists and new songs', () {
    final replay = buildReplay(
      label: 'November',
      plays: const [(path: '/a', plays: 2), (path: '/b', plays: 1)],
      songs: const [a, b],
      times: [
        (path: '/a', at: DateTime(2026, 11, 2, 22, 5)), // a Monday night
        (path: '/a', at: DateTime(2026, 11, 2, 23, 40)),
        (path: '/b', at: DateTime(2026, 11, 7, 9)),
      ],
      firstPlays: {
        '/a': DateTime(2026, 10, 20), // before November: not new
        '/b': DateTime(2026, 11, 7, 9),
      },
      from: DateTime(2026, 11),
    )!;

    expect(replay.days, 2);
    expect(replay.byHour[22], 1);
    expect(replay.byHour[23], 1);
    expect(replay.byHour[9], 1);
    expect(replay.byWeekday[0], 2); // Monday
    expect(replay.byWeekday[5], 1); // Saturday
    expect(replay.artistCount, 2);
    expect(replay.topArtistSongs, 1);
    expect(replay.newSongs, [b]);
  });

  test(
    'finds the busiest day, the longest run of days and a song on repeat',
    () {
      final replay = buildReplay(
        label: 'November',
        plays: const [(path: '/a', plays: 4), (path: '/b', plays: 2)],
        songs: const [a, b],
        times: [
          (path: '/a', at: DateTime(2026, 11, 3, 8)),
          (path: '/b', at: DateTime(2026, 11, 4, 8)),
          // The 5th: A three times, B once, 13 minutes.
          (path: '/a', at: DateTime(2026, 11, 5, 8)),
          (path: '/a', at: DateTime(2026, 11, 5, 9)),
          (path: '/a', at: DateTime(2026, 11, 5, 10)),
          (path: '/b', at: DateTime(2026, 11, 5, 11)),
          (path: '/a', at: DateTime(2026, 11, 9, 8)), // the run is broken
        ],
      )!;

      expect(replay.busiestDay, (
        DateTime(2026, 11, 5),
        const Duration(minutes: 13),
      ));
      expect(replay.streak, 3);
      expect(replay.onRepeat, (a, 3, DateTime(2026, 11, 5)));
      expect(replay.topShare, 1);
    },
  );

  test('a song twice in a day is not on repeat; a run can cross a month', () {
    final replay = buildReplay(
      label: '2026',
      plays: const [(path: '/a', plays: 2)],
      songs: const [a],
      times: [
        (path: '/a', at: DateTime(2026, 10, 31, 23)),
        (path: '/a', at: DateTime(2026, 11, 1, 1)),
      ],
    )!;

    expect(replay.onRepeat, isNull);
    expect(replay.streak, 2);
  });
}

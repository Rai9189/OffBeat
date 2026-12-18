import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/song.dart';
import 'database_provider.dart';
import 'library_provider.dart';

enum ReplayPeriod { month, year }

/// A stretch of listening, summed up.
typedef Replay = ({
  /// "November" or "2026".
  String label,

  /// Counted plays times song length: a close guess, since a play counts
  /// after 30 seconds.
  Duration time,
  int plays,
  int songCount,

  /// Most played first, with their play counts.
  List<(Song, int)> topSongs,
  (String, int)? topArtist,

  /// How many of the top artist's songs were played, and a cover of theirs.
  int topArtistSongs,
  String? topArtistCover,
  int artistCount,

  /// Days with at least one play.
  int days,

  /// Plays per hour of the day (0-23) and per weekday (Monday first).
  List<int> byHour,
  List<int> byWeekday,

  /// Songs first ever played in this stretch, most played first.
  List<Song> newSongs,

  /// The day with the most time listened, and that time.
  (DateTime, Duration)? busiestDay,

  /// The most days in a row with at least one play.
  int streak,

  /// The song played most times on one day, when that was three or more:
  /// the song, how many times, and the day.
  (Song, int, DateTime)? onRepeat,

  /// The top five songs' share of all plays, 0 to 1: high for a listener
  /// who sticks to favourites, low for one who roams.
  double topShare,
});

const _months = [
  'January', 'February', 'March', 'April', 'May', 'June', 'July', //
  'August', 'September', 'October', 'November', 'December',
];

/// Where a stretch starts and ends, from now.
(DateTime, DateTime) _range(ReplayPeriod period) {
  final now = DateTime.now();
  return period == ReplayPeriod.month
      ? (DateTime(now.year, now.month), DateTime(now.year, now.month + 1))
      : (DateTime(now.year), DateTime(now.year + 1));
}

final _timesProvider =
    StreamProvider.family<List<({String path, DateTime at})>, ReplayPeriod>((
      ref,
      period,
    ) {
      final (from, to) = _range(period);
      return ref.watch(songRepositoryProvider).watchPlayTimesBetween(from, to);
    });

final _firstPlaysProvider = StreamProvider<Map<String, DateTime>>(
  (ref) => ref.watch(songRepositoryProvider).watchFirstPlays(),
);

final _playsProvider =
    StreamProvider.family<List<({String path, int plays})>, ReplayPeriod>((
      ref,
      period,
    ) {
      final now = DateTime.now();
      final from = period == ReplayPeriod.month
          ? DateTime(now.year, now.month)
          : DateTime(now.year);
      final to = period == ReplayPeriod.month
          ? DateTime(now.year, now.month + 1)
          : DateTime(now.year + 1);
      return ref.watch(songRepositoryProvider).watchPlaysBetween(from, to);
    });

/// This month's or this year's listening; null before anything was played.
final replayProvider = Provider.family<Replay?, ReplayPeriod>((ref, period) {
  final now = DateTime.now();
  return buildReplay(
    label: period == ReplayPeriod.month
        ? _months[now.month - 1]
        : '${now.year}',
    plays: ref.watch(_playsProvider(period)).value ?? const [],
    songs: ref.watch(allSongsProvider).value ?? const [],
    times: ref.watch(_timesProvider(period)).value ?? const [],
    firstPlays: ref.watch(_firstPlaysProvider).value ?? const {},
    from: _range(period).$1,
  );
});

/// Sums up [plays] (per song path, most first) using the library's [songs].
/// Plays of songs no longer in the library are left out.
Replay? buildReplay({
  required String label,
  required List<({String path, int plays})> plays,
  required List<Song> songs,
  List<({String path, DateTime at})> times = const [],
  Map<String, DateTime> firstPlays = const {},
  DateTime? from,
}) {
  final byPath = {for (final song in songs) song.path: song};
  final top = [
    for (final entry in plays)
      if (byPath[entry.path] case final song?) (song, entry.plays),
  ];
  if (top.isEmpty) return null;

  var time = Duration.zero;
  var total = 0;
  final artists = <String, int>{};
  for (final (song, count) in top) {
    time += (song.duration ?? Duration.zero) * count;
    total += count;
    if (song.artist != Song.unknownArtist) {
      artists.update(song.artist, (n) => n + count, ifAbsent: () => count);
    }
  }
  final topArtist = artists.entries.isEmpty
      ? null
      : artists.entries.reduce((a, b) => b.value > a.value ? b : a);
  final artistSongs = [
    for (final (song, _) in top)
      if (song.artist == topArtist?.key) song,
  ];

  final byHour = List.filled(24, 0);
  final byWeekday = List.filled(7, 0);
  final days = <DateTime>{};
  final dayTime = <DateTime, Duration>{};
  final dayPlays = <(DateTime, String), int>{};
  for (final (:path, :at) in times) {
    byHour[at.hour]++;
    byWeekday[at.weekday - 1]++;
    final day = DateTime(at.year, at.month, at.day);
    days.add(day);
    final song = byPath[path];
    if (song == null) continue;
    dayTime.update(
      day,
      (t) => t + (song.duration ?? Duration.zero),
      ifAbsent: () => song.duration ?? Duration.zero,
    );
    dayPlays.update((day, path), (n) => n + 1, ifAbsent: () => 1);
  }
  final busiest = dayTime.entries.isEmpty
      ? null
      : dayTime.entries.reduce((a, b) => b.value > a.value ? b : a);
  final repeat = dayPlays.entries.isEmpty
      ? null
      : dayPlays.entries.reduce((a, b) => b.value > a.value ? b : a);

  // Days in a row. Each day is a calendar date, so a DST hour doesn't
  // break a run.
  final sorted = days.toList()..sort();
  var streak = sorted.isEmpty ? 0 : 1;
  var run = 1;
  for (var i = 1; i < sorted.length; i++) {
    final previous = sorted[i - 1];
    final next = DateTime(previous.year, previous.month, previous.day + 1);
    run = sorted[i] == next ? run + 1 : 1;
    if (run > streak) streak = run;
  }
  final topFive = top.take(5).fold(0, (sum, entry) => sum + entry.$2);

  return (
    label: label,
    time: time,
    plays: total,
    songCount: top.length,
    topSongs: top.take(5).toList(),
    topArtist: topArtist == null ? null : (topArtist.key, topArtist.value),
    topArtistSongs: artistSongs.length,
    topArtistCover: artistSongs
        .where((song) => song.coverPath != null)
        .firstOrNull
        ?.coverPath,
    artistCount: artists.length,
    days: days.length,
    byHour: byHour,
    byWeekday: byWeekday,
    newSongs: [
      for (final (song, _) in top)
        if (from != null && !(firstPlays[song.path]?.isBefore(from) ?? true))
          song,
    ],
    busiestDay: busiest == null ? null : (busiest.key, busiest.value),
    streak: streak,
    onRepeat: repeat == null || repeat.value < 3
        ? null
        : (byPath[repeat.key.$2]!, repeat.value, repeat.key.$1),
    topShare: total == 0 ? 0 : topFive / total,
  );
}

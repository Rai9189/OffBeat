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

final _timesProvider = StreamProvider.family<List<DateTime>, ReplayPeriod>((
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
  List<DateTime> times = const [],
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
  for (final at in times) {
    byHour[at.hour]++;
    byWeekday[at.weekday - 1]++;
    days.add(DateTime(at.year, at.month, at.day));
  }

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
  );
}

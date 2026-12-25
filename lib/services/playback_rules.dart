import 'dart:math';

import '../models/song.dart';

/// The pitch factor just_audio uses for [semitones] (12 = one octave up).
double semitonesToPitch(double semitones) => pow(2, semitones / 12).toDouble();

double pitchToSemitones(double pitch) => 12 * log(pitch) / ln2;

/// The volume at [position] in a song of [duration] that fades in over its
/// first [fade] and out over its last.
double fadeVolume(Duration position, Duration? duration, Duration fade) {
  if (fade <= Duration.zero) return 1;
  final fadeMs = fade.inMilliseconds;
  final fadeIn = position.inMilliseconds / fadeMs;
  final fadeOut = duration == null
      ? 1.0
      : (duration - position).inMilliseconds / fadeMs;
  return min(fadeIn, fadeOut).clamp(0.0, 1.0);
}

/// Whether a song at [position] is too close to its end to swap its file
/// (karaoke on or off): the next song plays the new file anyway.
bool nearSongEnd(Duration position, Duration? duration) =>
    duration != null && duration - position < const Duration(seconds: 10);

/// How far to move the second player so it plays where the [main] one
/// is, given both positions; zero when they are already within a few
/// milliseconds, too close to hear.
Duration handOverOffset(Duration main, Duration tail) {
  final off = main - tail;
  return off.abs() <= const Duration(milliseconds: 8) ? Duration.zero : off;
}

/// Whether the next song should start fading in at [position]: [fade]
/// before the end, in songs long enough to fade in and out.
bool startsCrossfade(Duration position, Duration? duration, Duration fade) =>
    fade > Duration.zero &&
    duration != null &&
    duration > fade * 2 &&
    duration - position <= fade &&
    position > fade;

/// The queue index to go to after the song at [failed] couldn't play, in a
/// queue of [length] songs after [skips] failures in a row; null to stop.
int? nextAfterError(int? failed, int length, int skips) {
  if (failed == null || skips >= 3) return null;
  final next = failed + 1;
  return next < length ? next : null;
}

/// The indexes of queue entries, other than [current], that play another
/// file ([playing]) than they should ([wanted]), last first, so swapping
/// one doesn't move the others.
List<int> entriesToSwap(
  List<String> playing,
  List<String> wanted,
  int? current,
) => [
  for (var i = playing.length - 1; i >= 0; i--)
    if (i != current && playing[i] != wanted[i]) i,
];

/// The queue index [offset] songs away from [current] in play [order]
/// (the shuffled order when shuffle is on), or null past either end.
int? songInPlayOrder(List<int> order, int? current, int offset) {
  if (current == null) return null;
  final at = order.indexOf(current);
  if (at < 0) return null;
  final to = at + offset;
  return to >= 0 && to < order.length ? order[to] : null;
}

/// Whether [queue] is still just the song at [path], as a screen that
/// played it alone left it: otherwise someone chose other songs since.
bool onlySong(List<Song> queue, String path) =>
    queue.length == 1 && queue.single.path == path;

/// Whether pressing Previous at [position] restarts the current song.
bool restartsOnPrevious(Duration position) =>
    position > const Duration(seconds: 3);

/// [songs] shuffled around the song at [index]: the ones already [played]
/// (paths, oldest first) go before it in that order, so Previous goes back
/// to them; the rest are shuffled after it.
List<Song> shuffledFrom(
  List<Song> songs,
  int index, [
  Random? random,
  List<String> played = const [],
]) {
  final current = songs[index];
  final rest = [...songs]..removeAt(index);
  final before = <Song>[];
  for (final path in played) {
    if (path == current.path) continue;
    final at = rest.indexWhere((s) => s.path == path);
    if (at >= 0) before.add(rest.removeAt(at));
  }
  return [...before, current, ...rest..shuffle(random)];
}

/// [played] with [path] moved to the end, as the song just heard; keeps
/// the last 100. Once every song of [queue] has had its turn a new round
/// starts with [path] alone, so a shuffle still has songs to play after it.
List<String> heard(
  List<String> played,
  String path, [
  List<Song> queue = const [],
]) {
  final list = [...played.where((p) => p != path), path];
  if (queue.length > 1 && list.toSet().containsAll(queue.map((s) => s.path))) {
    return [path];
  }
  return list.length > 100 ? list.sublist(list.length - 100) : list;
}

/// [songs] with every copy of [oldPath] swapped for [song].
List<Song> withReplaced(List<Song> songs, String oldPath, Song song) => [
  for (final s in songs) s.path == oldPath ? song : s,
];

/// [queue] put back in the order of [original] (the queue before shuffling).
/// Songs added while shuffled go at the end; removed ones stay out.
List<Song> unshuffled(List<Song> original, List<Song> queue) {
  // ponytail: a song queued twice comes back once; fine for a music queue.
  final left = queue.toSet();
  return [
    for (final song in original)
      if (left.remove(song)) song,
    ...left,
  ];
}

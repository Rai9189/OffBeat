/// What happens when the queue reaches its end.
enum PlayerRepeatMode {
  /// Stop after the last song.
  off,

  /// Start the queue again from the first song.
  all,

  /// Repeat the current song.
  one;

  /// Order used by the repeat button: off → all → one → off.
  PlayerRepeatMode get next => values[(index + 1) % values.length];
}

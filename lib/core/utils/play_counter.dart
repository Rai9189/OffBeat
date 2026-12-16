/// Decides when a song counts as played: after 30 seconds of listening, or
/// for songs shorter than that once they played to the end. Seeking forward
/// is not listening, and skipping early doesn't count.
class PlayCounter {
  static const minimum = Duration(seconds: 30);

  /// Position updates come a few times a second; a bigger step is a seek.
  static const _maxStep = Duration(seconds: 2);

  Duration _listened = Duration.zero;
  Duration? _last;
  bool _counted = false;

  /// Starts over, for the next song.
  void reset() {
    _listened = Duration.zero;
    _last = null;
    _counted = false;
  }

  /// Feeds the player's position; true once per play, when it counts.
  bool update(Duration position, Duration? length) {
    final last = _last;
    _last = position;
    if (last == null) return false;

    final step = position - last;
    if (step.isNegative) {
      // Back at the start: the song plays again (repeat one). A very short
      // song on repeat counts once each [minimum] of listening, not every
      // round.
      if (position < const Duration(seconds: 1) && _listened >= minimum) {
        reset();
        _last = position;
      }
      return false;
    }
    if (step > _maxStep) return false;

    _listened += step;
    if (_counted) return false;
    // Updates rarely land on the very end, so a second early is the end.
    final needed = length != null && length < minimum
        ? length - const Duration(seconds: 1)
        : minimum;
    if (_listened < needed) return false;
    _counted = true;
    return true;
  }
}

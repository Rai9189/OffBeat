import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'player_provider.dart';

/// What the sleep timer does when time is up. Tests replace it.
final sleepActionProvider = Provider<void Function()>(
  (ref) =>
      () => ref.read(audioHandlerProvider).pause(),
);

/// The player's "pause when this song ends": [arm] calls back once it has,
/// [disarm] calls it off. Tests replace it.
final songEndStopProvider =
    Provider<
      ({void Function(void Function() onStopped) arm, void Function() disarm})
    >((ref) {
      final handler = ref.read(audioHandlerProvider);
      return (arm: handler.stopAtSongEnd, disarm: handler.cancelStopAtSongEnd);
    });

/// A sleep timer that is on: until a time, or until the playing song ends.
class Sleep {
  const Sleep.at(DateTime this.endsAt);
  const Sleep.afterSong() : endsAt = null;

  /// When the music stops; null for "after this song".
  final DateTime? endsAt;

  bool get afterSong => endsAt == null;
}

/// The sleep timer, or null when it is off.
final sleepTimerProvider = NotifierProvider<SleepTimer, Sleep?>(SleepTimer.new);

class SleepTimer extends Notifier<Sleep?> {
  Timer? _timer;

  @override
  Sleep? build() {
    ref.onDispose(() => _timer?.cancel());
    return null;
  }

  /// Pauses playback after [duration].
  void start(Duration duration) {
    _stop();
    _timer = Timer(duration, () {
      _timer = null;
      state = null;
      ref.read(sleepActionProvider)();
    });
    state = Sleep.at(DateTime.now().add(duration));
  }

  /// Pauses playback when the playing song ends.
  void afterThisSong() {
    _stop();
    ref.read(songEndStopProvider).arm(() {
      if (ref.mounted) state = null;
    });
    state = const Sleep.afterSong();
  }

  void cancel() {
    _stop();
    state = null;
  }

  void _stop() {
    _timer?.cancel();
    _timer = null;
    if (state?.afterSong ?? false) ref.read(songEndStopProvider).disarm();
  }
}

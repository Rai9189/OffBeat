import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'player_provider.dart';

/// What the sleep timer does when time is up. Tests replace it.
final sleepActionProvider = Provider<void Function()>(
  (ref) =>
      () => ref.read(audioHandlerProvider).pause(),
);

/// When the music will stop, or null when the sleep timer is off.
final sleepTimerProvider = NotifierProvider<SleepTimer, DateTime?>(
  SleepTimer.new,
);

class SleepTimer extends Notifier<DateTime?> {
  Timer? _timer;

  @override
  DateTime? build() {
    ref.onDispose(() => _timer?.cancel());
    return null;
  }

  /// Pauses playback after [duration].
  void start(Duration duration) {
    _timer?.cancel();
    _timer = Timer(duration, () {
      _timer = null;
      state = null;
      ref.read(sleepActionProvider)();
    });
    state = DateTime.now().add(duration);
  }

  void cancel() {
    _timer?.cancel();
    _timer = null;
    state = null;
  }
}

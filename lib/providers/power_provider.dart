import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';

import '../services/power.dart';
import 'download_provider.dart';
import 'player_provider.dart';

/// How many pages that keep the screen on are open ([KeepScreenOn]).
final watchedPagesProvider = NotifierProvider<WatchedPages, int>(
  WatchedPages.new,
);

class WatchedPages extends Notifier<int> {
  @override
  int build() => 0;

  void open() => state++;
  void close() => state = state > 0 ? state - 1 : 0;
}

/// Whether music is playing now.
final _playingProvider = Provider<bool>(
  (ref) => ref.watch(
    playerStateProvider.select((state) {
      final player = state.value;
      return player != null &&
          player.playing &&
          player.processingState != ProcessingState.completed;
    }),
  ),
);

/// How long the screen stays on after the music stops on a watched page.
const screenGrace = Duration(minutes: 5);

/// True while music plays and for [screenGrace] after it stops.
final _playedLatelyProvider = NotifierProvider<_PlayedLately, bool>(
  _PlayedLately.new,
);

class _PlayedLately extends Notifier<bool> {
  Timer? _timer;

  @override
  bool build() {
    ref.onDispose(() => _timer?.cancel());
    ref.listen(_playingProvider, (_, playing) {
      _timer?.cancel();
      if (playing) {
        state = true;
      } else if (state) {
        _timer = Timer(screenGrace, () => state = false);
      }
    });
    return ref.read(_playingProvider);
  }
}

/// Keeps the laptop awake while music plays or a download runs, and its
/// screen on while a watched page is open with music playing (or played
/// in the last [screenGrace]). Watch it once (BackgroundWork does).
final keepAwakeProvider = Provider<void>((ref) {
  if (!Platform.isWindows) return;
  final playing = ref.watch(_playingProvider);
  final playedLately = ref.watch(_playedLatelyProvider);
  final downloading = ref.watch(
    downloadProvider.select(
      (downloads) => downloads.jobs.any((job) => !job.done && !job.failed),
    ),
  );
  final watching = ref.watch(watchedPagesProvider) > 0;
  unawaited(
    keepAwake(
      keepAwakeFor(
        playing: playing,
        downloading: downloading,
        watching: watching,
        playedLately: playedLately,
      ),
    ),
  );
});

/// Marks [child] as a page that is watched rather than only listened to:
/// while it is open and music plays, the laptop's screen stays on.
class KeepScreenOn extends ConsumerStatefulWidget {
  const KeepScreenOn({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<KeepScreenOn> createState() => _KeepScreenOnState();
}

class _KeepScreenOnState extends ConsumerState<KeepScreenOn> {
  // Kept, as ref can't be used once the page is gone.
  late final _pages = ref.read(watchedPagesProvider.notifier);

  @override
  void initState() {
    super.initState();
    // Not while the tree is being built.
    scheduleMicrotask(_pages.open);
  }

  @override
  void dispose() {
    scheduleMicrotask(_pages.close);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

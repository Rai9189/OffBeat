import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/library_provider.dart';
import '../providers/natural_vocals_provider.dart';
import '../providers/play_count_provider.dart';
import '../providers/playback_memory_provider.dart';
import '../providers/player_provider.dart';
import '../providers/power_provider.dart';
import '../providers/song_sound_provider.dart';
import '../providers/sound_provider.dart';
import '../providers/trash_provider.dart';
import '../services/home_widget.dart';
import '../services/windows_media.dart';

/// Keeps the app-wide providers that work in the background going. It sits
/// above the navigator: Riverpod pauses a widget's providers while a page
/// covers it, and on HomeScreen they stopped under Now Playing (the laptop
/// then let its screen go off, plays weren't counted, and so on).
class BackgroundWork extends ConsumerWidget {
  const BackgroundWork({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(playbackMemoryProvider);
    ref.watch(songSoundProvider);
    // Kept going; only on/off, not its progress, rebuilds this widget.
    ref.watch(naturalVocalsProvider.select((v) => v.on));
    ref.watch(playCountProvider);
    ref.watch(soundEffectsProvider);
    ref.watch(homeWidgetProvider);
    ref.watch(windowsMediaProvider);
    ref.watch(mediaFavoriteProvider);
    ref.watch(lyricsAheadProvider);
    ref.watch(hiddenOutOfQueueProvider);
    ref.watch(keepAwakeProvider);
    ref.watch(trashSweepProvider);
    return child;
  }
}

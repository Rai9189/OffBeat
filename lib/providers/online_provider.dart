import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/song.dart';
import '../services/youtube.dart';
import 'database_provider.dart';
import 'player_provider.dart';

/// Whether the "Online features" switch is offered at all. Off while YouTube
/// refuses to stream most music to youtube_explode_dart (November 2026: it
/// stops after about a minute). Turn on to test again after an update.
const onlineFeaturesReady = false;

/// "Online features" in Settings. Off: OffBeat is fully offline, as before;
/// on: YouTube search and playback show up. Off unless switched on.
final onlineProvider = NotifierProvider<Online, bool>(Online.new);

class Online extends Notifier<bool> {
  @override
  bool build() {
    // Hidden: offline, whatever was saved before.
    if (!onlineFeaturesReady) return false;
    ref.read(settingsRepositoryProvider).getOnline().then((on) {
      if (ref.mounted) state = on;
    });
    return false;
  }

  Future<void> set(bool enabled) async {
    state = enabled;
    await ref.read(settingsRepositoryProvider).setOnline(enabled);
    if (!enabled) {
      // Offline means offline: online songs leave the queue too.
      final handler = ref.read(audioHandlerProvider);
      final queued = ref.read(queueProvider).value?.entries ?? const [];
      final online = {
        for (final entry in queued)
          if (entry.song.isOnline) entry.song.path,
      };
      if (online.isNotEmpty) await handler.removeSongs(online);
    }
  }
}

/// YouTube results for a search, as songs.
final youtubeSearchProvider = FutureProvider.autoDispose
    .family<List<Song>, String>((ref, query) async {
      if (query.trim().isEmpty) return const [];
      return YouTube.instance.search(query.trim());
    });

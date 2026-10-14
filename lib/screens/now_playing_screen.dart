import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme.dart';
import '../providers/database_provider.dart';
import '../providers/library_provider.dart';
import '../providers/player_provider.dart';
import '../widgets/cover_art.dart';
import '../widgets/player_controls.dart';
import '../widgets/seek_bar.dart';
import '../widgets/song_actions.dart';

/// Full-screen player: big cover, title, seek bar and all controls.
class NowPlayingScreen extends ConsumerWidget {
  const NowPlayingScreen({super.key});

  static Route<void> route() {
    return MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => const NowPlayingScreen(),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final song = ref.watch(currentSongProvider).value;
    final handler = ref.watch(audioHandlerProvider);
    final position = ref.watch(positionProvider).value ?? Duration.zero;
    final duration = ref.watch(durationProvider).value ?? song?.duration;
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Close',
          icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 32),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: const Text('Now Playing'),
        centerTitle: true,
        actions: [
          if (song != null) ...[
            IconButton(
              tooltip: 'Add to playlist',
              icon: const Icon(Icons.playlist_add),
              onPressed: () => showAddToPlaylist(context, ref, song),
            ),
            _FavoriteButton(path: song.path),
          ],
        ],
      ),
      body: song == null
          ? const Center(child: Text('Nothing is playing'))
          : SafeArea(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
                    child: Column(
                      children: [
                        Expanded(
                          child: Center(
                            child: CoverArt(
                              coverPath: song.coverPath,
                              borderRadius: 16,
                            ),
                          ),
                        ),
                        const SizedBox(height: 24),
                        Text(
                          song.title,
                          maxLines: 2,
                          textAlign: TextAlign.center,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.headlineSmall,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          [song.artist, ?song.album].join(' · '),
                          maxLines: 1,
                          textAlign: TextAlign.center,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.bodyLarge?.copyWith(
                            color: context.colors.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 16),
                        SeekBar(
                          position: position,
                          duration: duration ?? Duration.zero,
                          onSeek: handler.seek,
                        ),
                        const SizedBox(height: 8),
                        const PlayerControls(showModes: true),
                      ],
                    ),
                  ),
                ),
              ),
            ),
    );
  }
}

class _FavoriteButton extends ConsumerWidget {
  const _FavoriteButton({required this.path});

  final String path;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isFavorite = ref.watch(isFavoriteProvider(path));
    return IconButton(
      tooltip: isFavorite ? 'Remove from favorites' : 'Add to favorites',
      icon: Icon(isFavorite ? Icons.favorite : Icons.favorite_border),
      color: isFavorite ? context.colors.primary : null,
      onPressed: () =>
          ref.read(songRepositoryProvider).setFavorite(path, !isFavorite),
    );
  }
}

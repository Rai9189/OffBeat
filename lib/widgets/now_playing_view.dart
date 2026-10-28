import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme.dart';
import '../providers/database_provider.dart';
import '../providers/library_provider.dart';
import '../providers/player_provider.dart';
import '../services/lyrics_loader.dart';
import 'cover_art.dart';
import 'lyrics_view.dart';
import 'player_controls.dart';
import 'seek_bar.dart';
import 'sleep_timer_button.dart';
import 'queue_sheet.dart';
import 'song_list.dart';
import 'sound_sheet.dart';

/// Big cover, title, seek bar and all controls. Used full-screen on phones
/// and as the right-hand panel on wide windows.
class NowPlayingView extends ConsumerStatefulWidget {
  const NowPlayingView({super.key});

  @override
  ConsumerState<NowPlayingView> createState() => _NowPlayingViewState();
}

class _NowPlayingViewState extends ConsumerState<NowPlayingView> {
  /// Show lyrics instead of the cover (only when the song has lyrics).
  bool _showLyrics = false;

  @override
  Widget build(BuildContext context) {
    final song = ref.watch(currentSongProvider).value;
    if (song == null) {
      return Center(
        child: Text(
          'Nothing is playing',
          style: TextStyle(color: context.colors.onSurfaceVariant),
        ),
      );
    }

    final handler = ref.watch(audioHandlerProvider);
    final position = ref.watch(positionProvider).value ?? Duration.zero;
    final duration = ref.watch(durationProvider).value ?? song.duration;
    final textTheme = Theme.of(context).textTheme;
    final lyrics = ref.watch(lyricsProvider(song.path)).value ?? Lyrics.none;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
          child: Column(
            children: [
              Expanded(
                child: _showLyrics && !lyrics.isEmpty
                    ? LyricsView(
                        // A new view when the song or its lyrics change.
                        key: ValueKey((song.path, lyrics.text)),
                        lyrics: lyrics,
                      )
                    : Center(
                        child: Hero(
                          tag: nowPlayingCoverTag,
                          flightShuttleBuilder: coverFlightShuttle,
                          child: CoverArt(
                            coverPath: song.coverPath,
                            borderRadius: Radii.large,
                          ),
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
              const SizedBox(height: 8),
              // Always the same buttons, so the cover keeps its size from
              // song to song; Lyrics is greyed out when there are none.
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  IconButton(
                    tooltip: lyrics.isEmpty
                        ? 'No lyrics'
                        : _showLyrics
                        ? 'Show cover'
                        : 'Show lyrics',
                    isSelected: _showLyrics && !lyrics.isEmpty,
                    icon: const Icon(Icons.lyrics_outlined),
                    selectedIcon: const Icon(Icons.lyrics_rounded),
                    onPressed: lyrics.isEmpty
                        ? null
                        : () => setState(() => _showLyrics = !_showLyrics),
                  ),
                  const SleepTimerButton(),
                  IconButton(
                    tooltip: 'Sound',
                    icon: const Icon(Icons.graphic_eq_rounded),
                    onPressed: () => showSoundSheet(context),
                  ),
                  IconButton(
                    tooltip: 'Queue',
                    icon: const Icon(Icons.queue_music_rounded),
                    onPressed: () => showQueue(context),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Heart and ⋮ buttons for the current song.
class NowPlayingActions extends ConsumerWidget {
  const NowPlayingActions({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final song = ref.watch(currentSongProvider).value;
    if (song == null) return const SizedBox.shrink();

    final isFavorite = ref.watch(isFavoriteProvider(song.path));
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: isFavorite ? 'Remove from favorites' : 'Add to favorites',
          icon: Icon(
            isFavorite ? Icons.favorite_rounded : Icons.favorite_border_rounded,
          ),
          color: isFavorite ? context.colors.primary : null,
          onPressed: () => ref
              .read(songRepositoryProvider)
              .setFavorite(song.path, !isFavorite),
        ),
        SongMoreButton(song: song),
      ],
    );
  }
}

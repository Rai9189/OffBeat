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
                          child: CoverArt(
                            coverPath: song.coverPath,
                            borderRadius: 16,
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
              if (!lyrics.isEmpty)
                TextButton.icon(
                  onPressed: () => setState(() => _showLyrics = !_showLyrics),
                  icon: Icon(
                    _showLyrics ? Icons.album_outlined : Icons.lyrics_outlined,
                  ),
                  label: Text(_showLyrics ? 'Show cover' : 'Show lyrics'),
                )
              else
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
    );
  }
}

/// Sleep timer, queue, heart and ⋮ buttons for the current song.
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
        const SleepTimerButton(),
        IconButton(
          tooltip: 'Sound',
          icon: const Icon(Icons.graphic_eq),
          onPressed: () => showSoundSheet(context),
        ),
        IconButton(
          tooltip: 'Queue',
          icon: const Icon(Icons.queue_music),
          onPressed: () => showQueue(context),
        ),
        IconButton(
          tooltip: isFavorite ? 'Remove from favorites' : 'Add to favorites',
          icon: Icon(isFavorite ? Icons.favorite : Icons.favorite_border),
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

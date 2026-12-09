import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme.dart';
import '../models/song.dart';
import '../providers/database_provider.dart';
import '../providers/library_provider.dart';
import '../providers/player_provider.dart';
import '../services/lyrics_loader.dart';
import 'cover_art.dart';
import 'lyrics_view.dart';
import 'volume_control.dart';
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

    final isPlaying = ref.watch(playerStateProvider).value?.playing ?? false;
    final textTheme = Theme.of(context).textTheme;
    final lyricsState = ref.watch(lyricsProvider(song.path));
    final lyrics = lyricsState.value ?? Lyrics.none;
    // Still being read (a song jumped to): the lyrics side stays, empty for
    // a moment, rather than flashing the cover. The cover is for songs with
    // no lyrics.
    final loading = lyricsState.isLoading && !lyricsState.hasValue;

    // Cover and lyrics fade into each other.
    final art = AnimatedSwitcher(
      duration: context.motion(const Duration(milliseconds: 250)),
      child: _showLyrics && loading
          ? const SizedBox.expand(key: ValueKey('lyrics-loading'))
          : _showLyrics && !lyrics.isEmpty
          ? LyricsView(
              // A new view when the song or its lyrics change.
              key: ValueKey((song.path, lyrics.text)),
              lyrics: lyrics,
              songPath: song.path,
            )
          : Center(
              key: const ValueKey('cover'),
              // A little smaller while paused, so the state shows
              // from across the room. Starts from wherever it is
              // when play and pause follow each other quickly.
              child: AnimatedScale(
                scale: isPlaying ? 1 : 0.9,
                duration: context.motion(const Duration(milliseconds: 500)),
                curve: Curves.easeInOutCubic,
                child: Hero(
                  tag: nowPlayingCoverTag,
                  flightShuttleBuilder: coverFlightShuttle,
                  // The next song's cover fades in over the last.
                  child: AnimatedSwitcher(
                    duration: context.motion(const Duration(milliseconds: 250)),
                    child: CoverArt(
                      key: ValueKey(song.path),
                      coverPath: song.coverPath,
                      title: song.title,
                      artist: song.artist,
                      borderRadius: Radii.large,
                    ),
                  ),
                ),
              ),
            ),
    );
    final info = Row(
      children: [
        Expanded(
          // The next song's title and artist fade in, kept at
          // the left edge while both are showing.
          child: AnimatedSwitcher(
            duration: context.motion(const Duration(milliseconds: 250)),
            layoutBuilder: (current, previous) => Stack(
              alignment: Alignment.centerLeft,
              children: [...previous, ?current],
            ),
            child: Column(
              key: ValueKey(song.path),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  song.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.headlineSmall,
                ),
                const SizedBox(height: 4),
                Text(
                  song.details,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.bodyLarge?.copyWith(
                    color: context.colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
        FavoriteButton(song: song),
      ],
    );
    // Always the same buttons, so the cover keeps its size from song to
    // song; Lyrics is greyed out when there are none.
    final buttons = Row(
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
          icon: const Icon(Icons.queue_music_outlined),
          onPressed: () => showQueue(context),
        ),
        // The laptop's volume, as the player bar is covered here: a
        // speaker whose slider pops up under the mouse.
        if (!Platform.isAndroid) const VolumeControl(popup: true),
      ],
    );
    final controls = [
      info,
      const SizedBox(height: 20),
      PlayingSeekBar(fallback: song.duration),
      const SizedBox(height: 4),
      const PlayerControls(showModes: true),
      const SizedBox(height: 12),
      buttons,
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        // Sideways (a turned phone, a laptop window): cover or lyrics on the
        // left, everything else beside it, so nothing has to shrink.
        final sideBySide =
            constraints.maxWidth > constraints.maxHeight &&
            constraints.maxWidth >= 560;
        return Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: sideBySide ? 1100 : 480),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
              child: sideBySide
                  ? Row(
                      children: [
                        Expanded(child: art),
                        const SizedBox(width: 40),
                        Expanded(
                          child: Center(
                            child: SingleChildScrollView(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: controls,
                              ),
                            ),
                          ),
                        ),
                      ],
                    )
                  : Column(
                      children: [
                        Expanded(child: art),
                        const SizedBox(height: 24),
                        ...controls,
                      ],
                    ),
            ),
          ),
        );
      },
    );
  }
}

/// The seek bar on its own, so only it rebuilds as the song plays.
class PlayingSeekBar extends ConsumerWidget {
  const PlayingSeekBar({super.key, this.fallback, this.inline = false});

  final Duration? fallback;
  final bool inline;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final position = ref.watch(positionProvider).value ?? Duration.zero;
    final duration = ref.watch(durationProvider).value ?? fallback;
    return SeekBar(
      position: position,
      duration: duration ?? Duration.zero,
      onSeek: ref.read(audioHandlerProvider).seek,
      inline: inline,
    );
  }
}

/// The ⋮ button for the current song.
class NowPlayingActions extends ConsumerWidget {
  const NowPlayingActions({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final song = ref.watch(currentSongProvider).value;
    if (song == null) return const SizedBox.shrink();
    return SongMoreButton(song: song);
  }
}

/// The heart next to the title.
class FavoriteButton extends ConsumerWidget {
  const FavoriteButton({super.key, required this.song});

  final Song song;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final path = song.path;
    final isFavorite = ref.watch(isFavoriteProvider(path));
    return IconButton(
      tooltip: isFavorite ? 'Remove from favorites' : 'Add to favorites',
      icon: _Pop(
        // A new song starts fresh: only a tap on this one bounces.
        key: ValueKey(path),
        on: isFavorite,
        child: Icon(
          isFavorite ? Icons.favorite_rounded : Icons.favorite_border_rounded,
        ),
      ),
      color: isFavorite
          ? context.colors.primary
          : context.colors.onSurfaceVariant,
      onPressed: () {
        HapticFeedback.lightImpact();
        ref.read(songRepositoryProvider).setFavorite(path, !isFavorite);
      },
    );
  }
}

/// Gives [child] a quick bounce when [on] turns true, e.g. a heart being
/// filled, so it's clear the tap did something.
class _Pop extends StatefulWidget {
  const _Pop({super.key, required this.on, required this.child});

  final bool on;
  final Widget child;

  @override
  State<_Pop> createState() => _PopState();
}

class _PopState extends State<_Pop> with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 300),
  );

  // Up to 1.3 and back, settling without wobbling.
  late final _scale = TweenSequence([
    TweenSequenceItem(
      tween: Tween(
        begin: 1.0,
        end: 1.3,
      ).chain(CurveTween(curve: Curves.easeOut)),
      weight: 40,
    ),
    TweenSequenceItem(
      tween: Tween(
        begin: 1.3,
        end: 1.0,
      ).chain(CurveTween(curve: Curves.easeIn)),
      weight: 60,
    ),
  ]).animate(_controller);

  @override
  void didUpdateWidget(_Pop old) {
    super.didUpdateWidget(old);
    if (widget.on && !old.on && !MediaQuery.disableAnimationsOf(context)) {
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      ScaleTransition(scale: _scale, child: widget.child);
}

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme.dart';
import '../models/repeat_mode.dart';
import '../providers/player_provider.dart';

/// Previous, play/pause and next buttons, with optional shuffle and repeat
/// buttons on the sides.
class PlayerControls extends ConsumerWidget {
  const PlayerControls({super.key, this.showModes = false, this.dense = false});

  /// Also show the shuffle and repeat buttons (used on Now Playing).
  final bool showModes;

  /// Smaller buttons, for the laptop layout's player bar.
  final bool dense;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final handler = ref.watch(audioHandlerProvider);
    final isPlaying = ref.watch(playerStateProvider).value?.playing ?? false;

    return Row(
      mainAxisAlignment: showModes
          ? MainAxisAlignment.spaceBetween
          : MainAxisAlignment.center,
      children: [
        if (showModes) const _ShuffleButton(),
        IconButton(
          tooltip: 'Previous',
          iconSize: dense ? 28 : 36,
          icon: const Icon(Icons.skip_previous_rounded),
          onPressed: () {
            HapticFeedback.selectionClick();
            handler.skipToPrevious();
          },
        ),
        if (!showModes) const SizedBox(width: 16),
        _PressScale(
          child: IconButton.filled(
            tooltip: isPlaying ? 'Pause' : 'Play',
            iconSize: dense ? 28 : 40,
            style: IconButton.styleFrom(
              backgroundColor: context.colors.primary,
              foregroundColor: context.colors.onPrimary,
            ),
            icon: PlayPauseIcon(isPlaying: isPlaying),
            onPressed: () {
              // A light tap felt in the hand, as in other music apps.
              HapticFeedback.lightImpact();
              isPlaying ? handler.pause() : handler.play();
            },
          ),
        ),
        if (!showModes) const SizedBox(width: 16),
        IconButton(
          tooltip: 'Next',
          iconSize: dense ? 28 : 36,
          icon: const Icon(Icons.skip_next_rounded),
          onPressed: () {
            HapticFeedback.selectionClick();
            handler.skipToNext();
          },
        ),
        if (showModes) const _RepeatButton(),
      ],
    );
  }
}

/// The play or pause icon; one fades and turns into the other.
class PlayPauseIcon extends StatelessWidget {
  const PlayPauseIcon({super.key, required this.isPlaying});

  final bool isPlaying;

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: context.motion(const Duration(milliseconds: 150)),
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: ScaleTransition(
          scale: Tween(begin: 0.6, end: 1.0).animate(animation),
          child: child,
        ),
      ),
      child: Icon(
        isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
        key: ValueKey(isPlaying),
      ),
    );
  }
}

/// Shrinks [child] a little from the moment the finger lands on it.
class _PressScale extends StatefulWidget {
  const _PressScale({required this.child});

  final Widget child;

  @override
  State<_PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<_PressScale> {
  bool _down = false;

  void _press(bool down) => setState(() => _down = down);

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (_) => _press(true),
      onPointerUp: (_) => _press(false),
      onPointerCancel: (_) => _press(false),
      child: AnimatedScale(
        scale: _down ? 0.92 : 1,
        duration: const Duration(milliseconds: 100),
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
  }
}

class _ShuffleButton extends ConsumerWidget {
  const _ShuffleButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enabled = ref.watch(shuffleProvider).value ?? false;
    return IconButton(
      tooltip: enabled ? 'Shuffle on' : 'Shuffle off',
      isSelected: enabled,
      icon: const Icon(Icons.shuffle_rounded),
      color: enabled ? context.colors.primary : context.colors.onSurfaceVariant,
      style: _modeStyle(context, on: enabled),
      onPressed: ref.read(audioHandlerProvider).toggleShuffle,
    );
  }
}

class _RepeatButton extends ConsumerWidget {
  const _RepeatButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(repeatModeProvider).value ?? PlayerRepeatMode.off;
    final (icon, tooltip) = switch (mode) {
      PlayerRepeatMode.off => (Icons.repeat_rounded, 'Repeat off'),
      PlayerRepeatMode.all => (Icons.repeat_rounded, 'Repeat all'),
      PlayerRepeatMode.one => (Icons.repeat_one_rounded, 'Repeat one'),
    };
    final on = mode != PlayerRepeatMode.off;
    return IconButton(
      tooltip: tooltip,
      isSelected: on,
      icon: Icon(icon),
      color: on ? context.colors.primary : context.colors.onSurfaceVariant,
      style: _modeStyle(context, on: on),
      onPressed: ref.read(audioHandlerProvider).cycleRepeatMode,
    );
  }
}

/// A tinted circle behind shuffle and repeat while they are on, so their
/// state doesn't depend on telling two colors apart.
ButtonStyle? _modeStyle(BuildContext context, {required bool on}) => on
    ? IconButton.styleFrom(
        backgroundColor: context.colors.primary.withValues(alpha: 0.16),
      )
    : null;

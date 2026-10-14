import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme.dart';
import '../providers/player_provider.dart';

/// Previous, play/pause and next buttons.
class PlayerControls extends ConsumerWidget {
  const PlayerControls({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final handler = ref.watch(audioHandlerProvider);
    final isPlaying = ref.watch(playerStateProvider).value?.playing ?? false;

    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        IconButton(
          tooltip: 'Previous',
          iconSize: 36,
          icon: const Icon(Icons.skip_previous_rounded),
          onPressed: handler.previous,
        ),
        const SizedBox(width: 16),
        IconButton.filled(
          tooltip: isPlaying ? 'Pause' : 'Play',
          iconSize: 40,
          style: IconButton.styleFrom(
            backgroundColor: OffBeatColors.accent,
            foregroundColor: OffBeatColors.ink,
          ),
          icon: Icon(
            isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
          ),
          onPressed: isPlaying ? handler.pause : handler.play,
        ),
        const SizedBox(width: 16),
        IconButton(
          tooltip: 'Next',
          iconSize: 36,
          icon: const Icon(Icons.skip_next_rounded),
          onPressed: handler.next,
        ),
      ],
    );
  }
}

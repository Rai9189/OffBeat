import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme.dart';
import '../providers/sleep_timer_provider.dart';
import 'dialogs.dart';
import 'glass.dart';

/// Moon button that sets or cancels the sleep timer.
class SleepTimerButton extends ConsumerWidget {
  const SleepTimerButton({super.key});

  static const options = [15, 30, 45, 60, 90];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sleep = ref.watch(sleepTimerProvider);

    return IconButton(
      tooltip: switch (sleep) {
        null => 'Sleep timer',
        Sleep(afterSong: true) => 'Sleep timer: stops after this song',
        Sleep(:final endsAt?) =>
          'Sleep timer: stops at ${_clock(context, endsAt)}',
        _ => 'Sleep timer',
      },
      icon: const Icon(Icons.bedtime_outlined),
      color: sleep != null ? context.colors.primary : null,
      onPressed: () => _showOptions(context, ref, sleep),
    );
  }

  Future<void> _showOptions(BuildContext context, WidgetRef ref, Sleep? sleep) {
    final timer = ref.read(sleepTimerProvider.notifier);
    return showGlassSheet<void>(
      context: context,
      builder: (sheetContext) {
        void pick(VoidCallback action) {
          action();
          Navigator.of(sheetContext).pop();
        }

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SheetTitle(
              'Sleep timer',
              subtitle: switch (sleep) {
                null => 'Pause the music after…',
                Sleep(:final endsAt?) =>
                  'Music stops at ${_clock(context, endsAt)}',
                _ => 'Music stops after this song',
              },
            ),
            // One row of pills, a tap away; the numbers line up.
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Row(
                children: [
                  for (final (i, minutes) in options.indexed) ...[
                    if (i > 0) const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton.tonal(
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(52),
                          padding: EdgeInsets.zero,
                        ),
                        onPressed: () =>
                            pick(() => timer.start(Duration(minutes: minutes))),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '$minutes',
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                            const Text('min', style: TextStyle(fontSize: 11)),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: FilledButton.tonalIcon(
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                ),
                onPressed: () => pick(timer.afterThisSong),
                icon: const Icon(Icons.music_note_outlined),
                label: const Text('After this song'),
              ),
            ),
            if (sleep != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: TextButton.icon(
                  style: TextButton.styleFrom(
                    foregroundColor: context.colors.error,
                    minimumSize: const Size.fromHeight(44),
                  ),
                  onPressed: () => pick(timer.cancel),
                  icon: const Icon(Icons.timer_off_outlined),
                  label: const Text('Turn off'),
                ),
              ),
            const SizedBox(height: 8),
          ],
        );
      },
    );
  }

  static String _clock(BuildContext context, DateTime time) =>
      TimeOfDay.fromDateTime(time).format(context);
}

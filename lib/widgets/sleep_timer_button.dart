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
    final endsAt = ref.watch(sleepTimerProvider);
    final active = endsAt != null;

    return IconButton(
      tooltip: active
          ? 'Sleep timer: stops at ${_clock(context, endsAt)}'
          : 'Sleep timer',
      icon: Icon(active ? Icons.bedtime_outlined : Icons.bedtime_outlined),
      color: active ? context.colors.primary : null,
      onPressed: () => _showOptions(context, ref, endsAt),
    );
  }

  Future<void> _showOptions(
    BuildContext context,
    WidgetRef ref,
    DateTime? endsAt,
  ) {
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
              subtitle: endsAt == null
                  ? 'Pause the music after…'
                  : 'Music stops at ${_clock(context, endsAt)}',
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
            if (endsAt != null)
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

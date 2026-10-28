import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme.dart';
import '../providers/sleep_timer_provider.dart';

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
      icon: Icon(active ? Icons.bedtime_rounded : Icons.bedtime_outlined),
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
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: const Text('Sleep timer'),
              subtitle: Text(
                endsAt == null
                    ? 'Pause the music after…'
                    : 'Music stops at ${_clock(context, endsAt)}',
              ),
            ),
            for (final minutes in options)
              ListTile(
                leading: const Icon(Icons.timer_rounded),
                title: Text('$minutes minutes'),
                onTap: () {
                  timer.start(Duration(minutes: minutes));
                  Navigator.of(sheetContext).pop();
                },
              ),
            if (endsAt != null)
              ListTile(
                leading: const Icon(Icons.timer_off_rounded),
                title: const Text('Turn off'),
                onTap: () {
                  timer.cancel();
                  Navigator.of(sheetContext).pop();
                },
              ),
          ],
        ),
      ),
    );
  }

  static String _clock(BuildContext context, DateTime time) =>
      TimeOfDay.fromDateTime(time).format(context);
}

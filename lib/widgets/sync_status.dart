import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme.dart';
import '../providers/sync_provider.dart';
import 'glass.dart';

/// On the phone, over the mini player: songs copying to or from the laptop
/// while you use the rest of the app. Nothing when no copy runs.
class SyncProgressPill extends ConsumerWidget {
  const SyncProgressPill({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final progress = ref.watch(syncProvider.select((s) => s.progress));
    return AnimatedSize(
      duration: context.motion(const Duration(milliseconds: 220)),
      curve: Curves.easeOutCubic,
      child: progress == null
          ? const SizedBox(width: double.infinity)
          : Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
              child: Glass(
                borderRadius: BorderRadius.circular(Radii.pill),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                  child: Row(
                    children: [
                      Icon(
                        Icons.sync_rounded,
                        size: 18,
                        color: context.colors.primary,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          progress,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
    );
  }
}

/// At the foot of the laptop's sidebar while the laptop waits for the
/// phone: its code, and a way to turn it off.
class SyncHostRow extends ConsumerWidget {
  const SyncHostRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final code = ref.watch(syncProvider.select((s) => s.code));
    if (code == null) return const SizedBox.shrink();
    final muted = context.colors.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 8, 4, 12),
      child: Row(
        children: [
          Icon(Icons.sync_rounded, size: 18, color: context.colors.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Sync on · $code',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
          TextButton(
            onPressed: ref.read(syncProvider.notifier).stopHost,
            style: TextButton.styleFrom(foregroundColor: muted),
            child: const Text('Turn off'),
          ),
        ],
      ),
    );
  }
}

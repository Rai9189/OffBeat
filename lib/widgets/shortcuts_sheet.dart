import 'package:flutter/material.dart';

import '../core/theme.dart';
import 'dialogs.dart';

/// Every keyboard shortcut, opened with ?. They follow YouTube's.
class ShortcutsSheet extends StatelessWidget {
  const ShortcutsSheet({super.key});

  static const _groups = [
    (
      'Playback',
      [
        ('Space  /  K', 'Play / pause'),
        ('Shift + N', 'Next song'),
        ('Shift + P', 'Previous song'),
        ('→  /  ←', 'Forward / back 5 seconds'),
        ('L  /  J', 'Forward / back 10 seconds'),
        ('0 – 9', 'Jump to 0% – 90% of the song'),
        ('↑  /  ↓', 'Volume up / down'),
        ('M', 'Mute'),
        ('S', 'Shuffle'),
        ('R', 'Repeat'),
      ],
    ),
    (
      'App',
      [
        ('F', 'Open / close Now Playing'),
        ('C', 'Lyrics'),
        ('Q', 'Queue'),
        ('Ctrl + D', 'Add to / remove from favorites'),
        ('Ctrl + F', 'Search'),
        ('Esc', 'Close'),
        ('?', 'This list'),
      ],
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final text = Theme.of(context).textTheme;
    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          const SheetTitle('Keyboard shortcuts'),
          for (final (group, keys) in _groups) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Text(
                group,
                style: text.labelLarge?.copyWith(color: colors.primary),
              ),
            ),
            for (final (key, action) in keys)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 5,
                ),
                child: Row(
                  children: [
                    Expanded(child: Text(action, style: text.bodyMedium)),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: colors.onSurface.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: colors.onSurface.withValues(alpha: 0.15),
                        ),
                      ),
                      child: Text(key, style: text.labelMedium),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}

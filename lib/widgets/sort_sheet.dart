import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme.dart';
import '../core/utils/song_filter.dart';
import '../providers/library_provider.dart';

/// Sort options for the library. Changes apply right away, so the list
/// behind the sheet shows the result.
Future<void> showSortSheet(BuildContext context) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  builder: (_) => const SafeArea(child: _SortSheet()),
);

class _SortSheet extends ConsumerWidget {
  const _SortSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final options = ref.watch(librarySortProvider);
    final notifier = ref.read(librarySortProvider.notifier);
    final textTheme = Theme.of(context).textTheme;

    Widget choice(SongSort sort) {
      final selected = sort == options.by;
      return ListTile(
        dense: true,
        selected: selected,
        selectedColor: context.colors.primary,
        leading: Icon(
          selected
              ? Icons.radio_button_checked_rounded
              : Icons.radio_button_unchecked_rounded,
        ),
        title: Text(sort.label),
        // Each kind starts in its natural direction: A → Z, Newest, ...
        onTap: () => notifier.set(options.copyWith(by: sort, reversed: false)),
      );
    }

    // Two columns, filled top to bottom.
    final half = (SongSort.values.length / 2).ceil();
    final directions = options.by.directions;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text('Sort by', style: textTheme.titleLarge),
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  children: [
                    for (final sort in SongSort.values.take(half)) choice(sort),
                  ],
                ),
              ),
              Expanded(
                child: Column(
                  children: [
                    for (final sort in SongSort.values.skip(half)) choice(sort),
                  ],
                ),
              ),
            ],
          ),
          const Divider(height: 24),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: directions == null
                ? FilledButton.tonalIcon(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(44),
                      backgroundColor: context.colors.surfaceContainer,
                      foregroundColor: context.colors.onSurface,
                    ),
                    onPressed: notifier.shuffleAgain,
                    icon: const Icon(Icons.shuffle_rounded),
                    label: const Text('Shuffle again'),
                  )
                : SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<bool>(
                      showSelectedIcon: false,
                      segments: [
                        ButtonSegment(value: false, label: Text(directions.$1)),
                        ButtonSegment(value: true, label: Text(directions.$2)),
                      ],
                      selected: {options.reversed},
                      onSelectionChanged: (value) => notifier.set(
                        options.copyWith(reversed: value.single),
                      ),
                    ),
                  ),
          ),
          if (options.by.isText)
            SwitchListTile(
              title: const Text('Titles starting with a symbol go to #'),
              subtitle: const Text(
                'Off: the symbol is skipped, so "Fight" sorts under F. '
                'Numbers and other scripts are always under #.',
              ),
              value: options.symbolsLast,
              onChanged: (value) =>
                  notifier.set(options.copyWith(symbolsLast: value)),
            ),
        ],
      ),
    );
  }
}

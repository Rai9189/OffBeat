import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme.dart';
import '../core/utils/song_filter.dart';
import '../providers/library_provider.dart';
import 'dialogs.dart';
import 'glass.dart';

/// Sort options for the library. Changes apply right away, so the list
/// behind the sheet shows the result.
Future<void> showSortSheet(BuildContext context) => showGlassSheet<void>(
  context: context,
  builder: (_) => const SafeArea(child: _SortSheet()),
);

/// The orders most people use, shown first; the rest wait under More.
const _common = [
  SongSort.title,
  SongSort.artist,
  SongSort.album,
  SongSort.added,
  SongSort.playCount,
  SongSort.year,
];

/// A light list: a ✓ on the order in use, the common ones first, and the
/// direction as a grey segment under them.
class _SortSheet extends ConsumerStatefulWidget {
  const _SortSheet();

  @override
  ConsumerState<_SortSheet> createState() => _SortSheetState();
}

class _SortSheetState extends ConsumerState<_SortSheet> {
  /// Opens with the rest showing when the order in use is one of them.
  late bool _more = !_common.contains(ref.read(librarySortProvider).by);

  @override
  Widget build(BuildContext context) {
    final options = ref.watch(librarySortProvider);
    final notifier = ref.read(librarySortProvider.notifier);
    final colors = context.colors;
    final rest = [
      for (final sort in SongSort.values)
        if (!_common.contains(sort)) sort,
    ];

    Widget choice(SongSort sort) {
      final selected = sort == options.by;
      return ListTile(
        dense: true,
        selected: selected,
        selectedColor: colors.primary,
        title: Text(
          sort.label,
          style: TextStyle(
            fontSize: 15,
            fontWeight: selected ? FontWeight.w700 : null,
          ),
        ),
        trailing: selected ? const Icon(Icons.check_rounded) : null,
        // Each kind starts in its natural direction: A → Z, Newest, ...
        onTap: () => notifier.set(options.copyWith(by: sort, reversed: false)),
      );
    }

    final directions = options.by.directions;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // The sheet is already inset by 8.
          const SheetTitle('Sort by', padding: EdgeInsets.fromLTRB(8, 0, 8, 8)),
          for (final sort in _common) choice(sort),
          if (_more)
            for (final sort in rest) choice(sort)
          else
            ListTile(
              dense: true,
              title: Text(
                'More: ${rest.map((s) => s.label.toLowerCase()).join(', ')}',
                style: TextStyle(fontSize: 15, color: colors.onSurfaceVariant),
              ),
              trailing: const Icon(Icons.expand_more_rounded),
              onTap: () => setState(() => _more = true),
            ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: directions == null
                ? FilledButton.tonalIcon(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(44),
                      backgroundColor: colors.surfaceContainer,
                      foregroundColor: colors.onSurface,
                    ),
                    onPressed: notifier.shuffleAgain,
                    icon: const Icon(Icons.shuffle_rounded),
                    label: const Text('Shuffle again'),
                  )
                : _Direction(
                    labels: directions,
                    reversed: options.reversed,
                    onChanged: (reversed) =>
                        notifier.set(options.copyWith(reversed: reversed)),
                  ),
          ),
        ],
      ),
    );
  }
}

/// Two grey segments, the chosen one raised, instead of a loud accent.
class _Direction extends StatelessWidget {
  const _Direction({
    required this.labels,
    required this.reversed,
    required this.onChanged,
  });

  final (String, String) labels;
  final bool reversed;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    Widget segment(String label, bool value) {
      final on = reversed == value;
      return Expanded(
        child: Semantics(
          selected: on,
          button: true,
          child: Material(
            // The same "picked" look as the Library chips.
            color: on ? colors.onSurface : Colors.transparent,
            shape: const StadiumBorder(),
            child: InkWell(
              customBorder: const StadiumBorder(),
              onTap: () => onChanged(value),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: on ? colors.surface : colors.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(Radii.pill),
      ),
      child: Row(
        children: [segment(labels.$1, false), segment(labels.$2, true)],
      ),
    );
  }
}

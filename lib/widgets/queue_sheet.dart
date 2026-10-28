import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme.dart';
import '../providers/player_provider.dart';
import '../services/audio_handler.dart';
import 'song_tile.dart';

/// Shows the queue: tap a song to jump to it, drag to reorder, swipe to
/// remove.
Future<void> showQueue(BuildContext context) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  builder: (_) => SizedBox(
    height: MediaQuery.sizeOf(context).height * 0.75,
    // Its own messenger, so the Undo snackbar shows inside the sheet
    // instead of behind it.
    child: const ScaffoldMessenger(
      child: Scaffold(backgroundColor: Colors.transparent, body: QueueView()),
    ),
  ),
);

class QueueView extends ConsumerStatefulWidget {
  const QueueView({super.key});

  @override
  ConsumerState<QueueView> createState() => _QueueViewState();
}

class _QueueViewState extends ConsumerState<QueueView> {
  /// Height of a [SongTile] (a two-line ListTile) at the normal text size.
  static const _rowHeight = 72.0;

  /// Local copy, so a drag or swipe shows at once instead of waiting for
  /// the player.
  List<QueueEntry>? _entries;
  ScrollController? _scroll;

  @override
  void dispose() {
    _scroll?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(queueProvider, (_, next) {
      if (next.hasValue) setState(() => _entries = next.value!.entries);
    });
    final queue = ref.watch(queueProvider).value;
    final entries = _entries ?? queue?.entries ?? const [];
    final current = queue?.index;
    final isPlaying = ref.watch(playerStateProvider).value?.playing ?? false;
    final handler = ref.read(audioHandlerProvider);
    // Open with the current song near the top.
    // ponytail: rows grow with the phone's text size about as much as the
    // text; close enough to land near the current song.
    final rowHeight = MediaQuery.textScalerOf(context).scale(_rowHeight);
    _scroll ??= ScrollController(
      initialScrollOffset: ((current ?? 0) - 1).clamp(0, 1 << 30) * rowHeight,
    );

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 8, 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Queue · ${entries.length}',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              TextButton.icon(
                onPressed: current == null || current + 1 >= entries.length
                    ? null
                    : handler.clearUpcoming,
                icon: const Icon(Icons.clear_all_rounded),
                label: const Text('Clear upcoming'),
              ),
            ],
          ),
        ),
        Expanded(
          child: ReorderableListView.builder(
            scrollController: _scroll,
            buildDefaultDragHandles: false,
            itemCount: entries.length,
            onReorderItem: (from, to) {
              setState(() {
                final reordered = [...entries];
                reordered.insert(to, reordered.removeAt(from));
                _entries = reordered;
              });
              handler.moveInQueue(from, to);
            },
            itemBuilder: (context, index) {
              final entry = entries[index];
              final isCurrent = index == current;
              final tile = SongTile(
                song: entry.song,
                isCurrent: isCurrent,
                isPlaying: isPlaying,
                onTap: () => handler.skipToQueueItem(index),
                trailing: ReorderableDragStartListener(
                  index: index,
                  child: const Padding(
                    padding: EdgeInsets.all(12),
                    child: Icon(Icons.drag_handle_rounded),
                  ),
                ),
              );
              final key = ObjectKey(entry.id);
              // The current song can't be swiped away.
              if (isCurrent) return KeyedSubtree(key: key, child: tile);
              return Dismissible(
                key: key,
                direction: DismissDirection.endToStart,
                background: Container(
                  color: context.colors.surfaceContainer,
                  alignment: Alignment.centerRight,
                  padding: const EdgeInsets.only(right: 24),
                  child: const Icon(Icons.remove_circle_outline_rounded),
                ),
                onDismissed: (_) {
                  setState(() => _entries = [...entries]..removeAt(index));
                  handler.removeFromQueue(index);
                  ScaffoldMessenger.of(context)
                    ..hideCurrentSnackBar()
                    ..showSnackBar(
                      SnackBar(
                        content: Text('Removed "${entry.song.title}"'),
                        action: SnackBarAction(
                          label: 'Undo',
                          onPressed: () =>
                              handler.insertIntoQueue(index, entry.song),
                        ),
                      ),
                    );
                },
                child: tile,
              );
            },
          ),
        ),
      ],
    );
  }
}

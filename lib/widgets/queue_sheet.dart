import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme.dart';
import '../providers/player_provider.dart';
import '../services/audio_handler.dart';
import 'song_tile.dart';
import 'glass.dart';
import 'dialogs.dart';
import 'toast.dart';

/// Shows the queue: tap a song to jump to it, drag to reorder, swipe to
/// remove.
Future<void> showQueue(BuildContext context) => showGlassSheet<void>(
  context: context,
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
  const QueueView({super.key, this.onClose});

  /// Shows a close button beside the title (the laptop's side panel).
  final VoidCallback? onClose;

  @override
  ConsumerState<QueueView> createState() => _QueueViewState();
}

class _QueueViewState extends ConsumerState<QueueView>
    with SingleTickerProviderStateMixin {
  /// Height of a [SongTile] (a two-line ListTile) at the normal text size.
  static const _rowHeight = 72.0;

  /// Local copy, so a drag or swipe shows at once instead of waiting for
  /// the player.
  List<QueueEntry>? _entries;
  ScrollController? _scroll;

  /// Clear upcoming: the songs after the current one slide out one after
  /// another before they are gone, so it is clear what was cleared.
  late final _clearing = AnimationController(vsync: this);

  Future<void> _clearUpcoming(OffBeatAudioHandler handler, int current) async {
    _clearing.duration = context.motion(const Duration(milliseconds: 520));
    await _clearing.forward(from: 0);
    if (!mounted) return;
    setState(() {
      final entries = _entries;
      if (entries != null && current < entries.length) {
        _entries = entries.sublist(0, current + 1);
      }
      _clearing.value = 0;
    });
    await handler.clearUpcoming();
  }

  /// How far row [index] is in leaving, while upcoming songs are cleared:
  /// the nearest first, a few at a time.
  Animation<double> _leaving(int index, int? current) {
    if (current == null || index <= current) return kAlwaysDismissedAnimation;
    final start = ((index - current - 1).clamp(0, 6)) * 0.07;
    return CurvedAnimation(
      parent: _clearing,
      curve: Interval(start, start + 0.58, curve: Curves.easeInCubic),
    );
  }

  @override
  void dispose() {
    _clearing.dispose();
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
        SheetTitle(
          'Queue · ${entries.length}',
          padding: const EdgeInsets.fromLTRB(16, 0, 8, 4),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextButton.icon(
                onPressed:
                    current == null ||
                        current + 1 >= entries.length ||
                        _clearing.isAnimating
                    ? null
                    : () => _clearUpcoming(handler, current),
                icon: const Icon(Icons.clear_all_rounded),
                label: const Text('Clear upcoming'),
              ),
              if (widget.onClose case final onClose?)
                IconButton(
                  tooltip: 'Close',
                  icon: const Icon(Icons.close_rounded),
                  onPressed: onClose,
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
              final leaving = _leaving(index, current);
              final song = SongTile(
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
              final tile = SizeTransition(
                sizeFactor: ReverseAnimation(leaving),
                child: FadeTransition(
                  opacity: ReverseAnimation(leaving),
                  child: SlideTransition(
                    position: Tween(
                      begin: Offset.zero,
                      end: const Offset(0.2, 0),
                    ).animate(leaving),
                    child: song,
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
                      toast(
                        'Removed "${entry.song.title}"',
                        actionLabel: 'Undo',
                        onAction: () =>
                            handler.insertIntoQueue(index, entry.song),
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

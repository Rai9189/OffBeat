part of '../song_list.dart';

/// Replaces [PlayAllBar] while songs are selected: Cancel, the count, and
/// Select all.
class _SelectionHeader extends ConsumerWidget {
  const _SelectionHeader({
    required this.count,
    required this.allSelected,
    required this.onDone,
    required this.onSelectAll,
    this.selected,
  });

  final int count;
  final bool allSelected;
  final VoidCallback onDone;
  final ValueChanged<bool> onSelectAll;

  /// On the laptop: the selected songs, whose actions sit right here
  /// beside the count instead of in a bar over the list.
  final List<Song>? selected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selectAll = TextButton.icon(
      onPressed: () => onSelectAll(!allSelected),
      icon: Icon(
        allSelected ? Icons.remove_done_rounded : Icons.done_all_rounded,
        size: 18,
      ),
      label: Text(allSelected ? 'Select none' : 'Select all'),
    );
    final count = Text(
      '${this.count} selected',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.titleMedium,
    );
    final close = IconButton(
      tooltip: this.selected == null ? 'Cancel' : 'Cancel (Esc)',
      icon: const Icon(Icons.close_rounded),
      onPressed: onDone,
    );
    final selected = this.selected;
    if (selected == null) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Row(
          children: [
            close,
            Expanded(child: count),
            selectAll,
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 16, 4),
      child: Row(
        children: [
          close,
          const SizedBox(width: 4),
          count,
          const SizedBox(width: 12),
          selectAll,
          const SizedBox(height: 24, child: VerticalDivider(width: 24)),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final a in _selectionActions(
                    context,
                    ref,
                    selected,
                    onDone,
                  ))
                    TextButton.icon(
                      onPressed: a.onTap,
                      style: a.color == null
                          ? null
                          : TextButton.styleFrom(foregroundColor: a.color),
                      icon: Icon(a.icon, size: 18),
                      label: Text(a.label),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The actions for the selected songs, as a glass bar along the bottom
/// with icons and labels; Delete in red at the end.
/// What can be done with the selected songs.
typedef _Action = ({
  IconData icon,
  String label,
  VoidCallback? onTap,
  Color? color,
});

List<_Action> _selectionActions(
  BuildContext context,
  WidgetRef ref,
  List<Song> selected,
  VoidCallback onDone,
) {
  // Runs an action on the selected songs, then stops selecting. Waits for
  // it, so the bar (and its context) stays while the action asks
  // something, e.g. the delete confirmation.
  // Disabled until a song is ticked.
  VoidCallback? run(Future<void> Function(List<Song>) action) =>
      selected.isEmpty
      ? null
      : () async {
          await action(selected);
          if (context.mounted) onDone();
        };
  return [
    (
      icon: Icons.playlist_play_outlined,
      label: 'Play next',
      onTap: run((songs) => playNext(context, ref, songs)),
      color: null,
    ),
    (
      icon: Icons.playlist_add_outlined,
      label: 'Queue',
      onTap: run((songs) => addToQueue(context, ref, songs)),
      color: null,
    ),
    (
      icon: Icons.library_add_outlined,
      label: 'Playlist',
      onTap: run((songs) => showAddToPlaylist(context, ref, songs)),
      color: null,
    ),
    (
      icon: Icons.visibility_off_outlined,
      label: 'Hide',
      onTap: run((songs) => hideSongs(context, ref, songs)),
      color: null,
    ),
    (
      icon: Icons.delete_outline_rounded,
      label: 'Delete',
      onTap: run((songs) => deleteSongs(context, ref, songs)),
      color: context.colors.error,
    ),
  ];
}

/// The phone's action bar, where the tab bar was, in thumb reach.
class _SelectionActions extends ConsumerWidget {
  const _SelectionActions({required this.selected, required this.onDone});

  final List<Song> selected;
  final VoidCallback onDone;

  static const height = 64.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    Widget action(_Action a) {
      final shown = a.onTap == null
          ? colors.onSurface.withValues(alpha: 0.38)
          : a.color ?? colors.onSurface;
      return Expanded(
        child: InkWell(
          borderRadius: BorderRadius.circular(Radii.medium),
          onTap: a.onTap,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(a.icon, size: 22, color: shown),
              const SizedBox(height: 4),
              Text(
                a.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textScaler: MediaQuery.textScalerOf(context)
                    .clamp(maxScaleFactor: 1.3),
                style: Theme.of(context).textTheme.labelSmall
                    ?.copyWith(color: shown, fontWeight: FontWeight.w700),
              ),
            ],
          ),
        ),
      );
    }

    return Glass(
      color: colors.glassRaised,
      borderRadius: BorderRadius.circular(Radii.large),
      outlined: true,
      child: Material(
        type: MaterialType.transparency,
        child: SizedBox(
          height: height,
          child: Row(
            children: [
              for (final a in _selectionActions(context, ref, selected, onDone))
                action(a),
            ],
          ),
        ),
      ),
    );
  }
}

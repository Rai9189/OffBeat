part of '../song_list.dart';

/// "128 songs" with optional buttons, and wide Shuffle and Play buttons
/// below.
class PlayAllBar extends ConsumerWidget {
  const PlayAllBar({
    super.key,
    required this.songs,
    this.title,
    this.scanning = false,
    this.actions = const [],
    this.from,
  });

  final List<Song> songs;

  /// Where these songs come from, for Now Playing.
  final String? from;

  /// The song count; "128 songs" by default.
  final String? title;

  /// Shows a small spinner and "Scanning…" after the count.
  final bool scanning;

  /// Small buttons right of the count, e.g. Sort.
  final List<Widget> actions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count =
        title ?? '${songs.length} ${songs.length == 1 ? 'song' : 'songs'}';
    // Laptop: the buttons lead the row, left of the count, instead of
    // floating centered above the table.
    final wide = context.isWideLayout;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Column(
        children: [
          SizedBox(
            height: 48,
            child: Row(
              children: [
                // Takes all the room left of the buttons, so they stay at
                // the right edge.
                if (wide) ...[
                  SizedBox(
                    width: 320,
                    child: PlayShuffleButtons(
                      songs: songs,
                      from: from,
                      alignStart: true,
                    ),
                  ),
                  const SizedBox(width: 16),
                ],
                Expanded(
                  child: Row(
                    children: [
                      Flexible(
                        child: Text(
                          count,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      // Quiet, so it doesn't look like the list has to wait.
                      if (scanning) ...[
                        const SizedBox(width: 12),
                        const SizedBox.square(
                          dimension: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          switch (ref.watch(
                            libraryProvider.select((l) => l.progress),
                          )) {
                            (:final done, :final total) when total > 0 =>
                              'Scanning $done of $total',
                            _ => 'Scanning…',
                          },
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: context.colors.onSurfaceVariant,
                              ),
                        ),
                      ],
                    ],
                  ),
                ),
                ...actions,
              ],
            ),
          ),
          if (!wide) ...[
            const SizedBox(height: 4),
            PlayShuffleButtons(songs: songs, from: from),
          ],
        ],
      ),
    );
  }
}

/// Play and Shuffle as two quiet pills of the same size, the accent only on
/// their icon and label, and never wider than they need to be.
class PlayShuffleButtons extends ConsumerWidget {
  const PlayShuffleButtons({
    super.key,
    required this.songs,
    this.from,
    this.alignStart = false,
  });

  final List<Song> songs;

  /// Lined up on the left (laptop headers and bars) instead of centered.
  final bool alignStart;

  /// Where these songs come from, for Now Playing.
  final String? from;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Play in the accent and Shuffle outlined: both stand out on any page
    // color, including a cover-colored header.
    Widget pill(
      IconData icon,
      String label,
      VoidCallback onPressed, {
      bool main = false,
    }) => Flexible(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 180),
        child: main
            ? FilledButton.icon(
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(44),
                  backgroundColor: context.colors.primary,
                  foregroundColor: context.colors.onPrimary,
                ),
                onPressed: songs.isEmpty ? null : onPressed,
                icon: Icon(icon),
                label: Text(label),
              )
            : OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(44),
                  foregroundColor: context.colors.onSurface,
                  side: BorderSide(
                    color: context.colors.onSurface.withValues(alpha: 0.35),
                  ),
                ),
                onPressed: songs.isEmpty ? null : onPressed,
                icon: Icon(icon),
                label: Text(label),
              ),
      ),
    );
    return Row(
      mainAxisAlignment: alignStart
          ? MainAxisAlignment.start
          : MainAxisAlignment.center,
      children: [
        pill(Icons.play_arrow_rounded, 'Play', () {
          ref.read(playingFromProvider.notifier).set(from);
          ref.read(audioHandlerProvider).playAll(songs);
        }, main: true),
        const SizedBox(width: 12),
        pill(Icons.shuffle_rounded, 'Shuffle', () {
          ref.read(playingFromProvider.notifier).set(from);
          ref.read(audioHandlerProvider).shuffleAll(songs);
        }),
      ],
    );
  }
}

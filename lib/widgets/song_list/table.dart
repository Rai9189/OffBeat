part of '../song_list.dart';

/// Whether a table of [songs] should have an Album column: when at least
/// a quarter of them have an album, so it isn't a column of dashes.
bool showAlbumColumn(List<Song> songs) =>
    songs.where((s) => s.album?.trim().isNotEmpty ?? false).length * 4 >=
        songs.length &&
    songs.isNotEmpty;

/// Plays [songs] as the queue from [index]; shows a snackbar when the file
/// can't be played.
Future<void> playSongs(
  BuildContext context,
  WidgetRef ref,
  List<Song> songs,
  int index, {
  String? from,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  ref.read(playingFromProvider.notifier).set(from);
  try {
    await ref.read(audioHandlerProvider).playQueue(songs, index);
  } on PlayerException {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(toast("Can't play ${songs[index].title}"));
  }
}

/// Opens a song's ⋮ menu with a right click, where the pointer is, as
/// desktop apps do. The row stays lit while its menu is open, so it's
/// clear which song the menu is for.
class SongRightClick extends ConsumerStatefulWidget {
  const SongRightClick({
    super.key,
    required this.song,
    required this.child,
    this.onRemoveFromPlaylist,
  });

  final Song song;
  final Widget child;

  /// Inside a playlist: adds "Remove from playlist" to the menu.
  final VoidCallback? onRemoveFromPlaylist;

  @override
  ConsumerState<SongRightClick> createState() => _SongRightClickState();
}

class _SongRightClickState extends ConsumerState<SongRightClick> {
  var _open = false;

  Future<void> _show(TapUpDetails details) async {
    setState(() => _open = true);
    await showSongActions(
      context,
      ref,
      widget.song,
      at: details.globalPosition,
      onRemoveFromPlaylist: widget.onRemoveFromPlaylist,
    );
    if (mounted) setState(() => _open = false);
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    // Else screen readers find a second, nameless button here.
    excludeFromSemantics: true,
    onSecondaryTapUp: _show,
    child: DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        color: _open
            ? context.colors.onSurface.withValues(alpha: 0.08)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(Radii.small),
      ),
      child: widget.child,
    ),
  );
}

/// The column titles above the laptop table; a click orders the list by
/// that column, a second click reverses it.
/// The laptop table's column names; a click on one sorts by it.
class SongTableHeader extends StatelessWidget {
  const SongTableHeader({
    super.key,
    required this.sort,
    required this.onSort,
    this.showPlays = true,
    this.showAlbum = true,
    this.trailingWidth = 48,
  });

  final SortOptions? sort;
  final ValueChanged<SongSort>? onSort;
  final bool showPlays;
  final bool showAlbum;

  /// Room the rows keep after the heart: the ⋮ button (and a drag handle
  /// in a playlist).
  final double trailingWidth;

  @override
  Widget build(BuildContext context) {
    final muted = context.colors.onSurfaceVariant;
    Widget column(
      String label,
      SongSort? by, {
      // Text columns start at their left edge, like their values; the
      // short number columns sit in the middle.
      TextAlign align = TextAlign.center,
    }) {
      final sorted = by != null && sort?.by == by;
      // Small capitals, spaced: quieter than the songs under them.
      final text = Text(
        sorted
            ? '${label.toUpperCase()} ${sort!.reversed ? '▼' : '▲'}'
            : label.toUpperCase(),
        textAlign: align,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: sorted ? context.colors.primary : muted,
          letterSpacing: 1.1,
          fontWeight: FontWeight.w700,
        ),
      );
      final onSort = this.onSort;
      return by == null || onSort == null
          ? text
          // Says what a click does: these headers sort the list.
          : Tooltip(
              message: sorted
                  ? 'Reverse the order'
                  : 'Sort by ${by.label.toLowerCase()}',
              child: InkWell(
                borderRadius: BorderRadius.circular(Radii.small),
                onTap: () => onSort(by),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: text,
                ),
              ),
            );
    }

    return Container(
      // Lined up with the rows' rounded bands (8 + 8 on each side).
      padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: context.colors.surfaceContainer),
        ),
      ),
      child: Row(
        children: [
          SizedBox(width: SongTableColumns.number, child: column('#', null)),
          // Under the cover and the gaps beside it.
          const SizedBox(width: 16 + SongTableColumns.cover + 12),
          // Names centered over their columns; the songs' text starts at
          // the left edge, easier to run down a list.
          Expanded(
            flex: SongTableColumns.titleFlex(album: showAlbum),
            child: column('Title', SongSort.title),
          ),
          const SizedBox(width: 16),
          Expanded(
            flex: SongTableColumns.textFlex(album: showAlbum),
            child: column('Artist', SongSort.artist),
          ),
          if (showAlbum) ...[
            const SizedBox(width: 16),
            Expanded(
              flex: SongTableColumns.textFlex(album: showAlbum),
              child: column('Album', SongSort.album),
            ),
          ],
          const SizedBox(width: 16),
          SizedBox(
            width: SongTableColumns.added,
            child: column('Added', SongSort.added),
          ),
          if (showPlays)
            SizedBox(
              width: SongTableColumns.plays,
              child: column('Plays', SongSort.playCount),
            ),
          SizedBox(
            width: SongTableColumns.time,
            child: column('Time', SongSort.duration),
          ),
          // Under the heart and the ⋮ button.
          SizedBox(width: SongTableColumns.heart + trailingWidth),
        ],
      ),
    );
  }
}

/// Fades a sliver in and lifts it into place once, when it first shows:
/// switching between the Library's views then reads as a change of page
/// rather than a flash.
class SliverEnter extends StatelessWidget {
  const SliverEnter({super.key, required this.sliver, this.enabled = true});

  final Widget sliver;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    if (!enabled) return sliver;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: context.motion(const Duration(milliseconds: 220)),
      curve: Curves.easeOutCubic,
      builder: (context, t, child) => SliverOpacity(
        opacity: t,
        sliver: SliverPadding(
          padding: EdgeInsets.only(top: 16 * (1 - t)),
          sliver: child,
        ),
      ),
      child: sliver,
    );
  }
}

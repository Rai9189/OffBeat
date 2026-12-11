import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';

import '../core/layout.dart';
import '../core/theme.dart';
import '../core/utils/song_filter.dart';
import '../models/song.dart';
import '../providers/database_provider.dart';
import '../providers/library_provider.dart';
import '../providers/player_provider.dart';
import 'glass.dart';
import 'letter_scroller.dart';
import 'song_actions.dart';
import 'song_tile.dart';
import 'toast.dart';

/// Whether a song list is selecting songs. The phone's tab bar steps aside
/// meanwhile, so the selection's action bar can take its place.
final selectingSongsProvider = NotifierProvider<SelectingSongs, bool>(
  SelectingSongs.new,
);

class SelectingSongs extends Notifier<bool> {
  @override
  bool build() => false;

  void set(bool selecting) {
    if (ref.mounted) state = selecting;
  }
}

/// A scrollable list of songs under a top bar, with Shuffle and Play
/// buttons on top.
/// Tapping a song plays this list as the queue, starting at that song; ⋮
/// opens more actions; long-press starts selecting several songs.
class SongList extends ConsumerStatefulWidget {
  const SongList({
    super.key,
    required this.songs,
    this.empty,
    this.title,
    this.countLabel,
    this.listActions = const [],
    this.header,
    this.footer,
    this.scanning = false,
    this.onRefresh,
    this.letterOf,
    this.controller,
    this.showPlayAll = true,
    this.enter = false,
    this.numbered = false,
    this.sort,
    this.onSort,
    this.appBarActions = const [],
    this.from,
  });

  /// Where songs played from this list come from, for Now Playing; the
  /// [title] when not given.
  final String? from;

  /// Buttons in the top bar, right of the title.
  final List<Widget> appBarActions;

  /// How the list is ordered, for the laptop table's column headers.
  final SortOptions? sort;

  /// Called with a column's order when its header is clicked; without it
  /// the headers are plain labels.
  final ValueChanged<SongSort>? onSort;

  final List<Song> songs;

  /// The list's scroll, when the page around it needs to follow it.
  final ScrollController? controller;

  /// The count with Play and Shuffle above the songs; off when the header
  /// has its own buttons (album, artist pages).
  final bool showPlayAll;

  /// Fades the rows in when the list first shows, as when the Library
  /// switches to Songs from another view.
  final bool enter;

  /// Track numbers instead of covers (an album, where they'd all match).
  final bool numbered;

  /// Shown in the middle when [songs] is empty, e.g. an [EmptyState].
  final Widget? empty;

  /// The page title, e.g. "Library". No top bar when null.
  final String? title;

  /// Shown left of the Play all and Shuffle buttons; "128 songs" by default.
  final String? countLabel;

  /// Buttons next to the song count, e.g. Sort.
  final List<Widget> listActions;

  /// Between the title and the buttons, e.g. a search field.
  final Widget? header;

  /// Shown after the last song, e.g. a way to search further.
  final Widget? footer;

  /// Shows "Scanning…" next to the song count.
  final bool scanning;

  /// Pull down to refresh, when set.
  final Future<void> Function()? onRefresh;

  /// The A–Z or # letter of a song, for the letter strip. Without it the
  /// list gets a plain draggable scrollbar.
  final String Function(Song)? letterOf;

  @override
  ConsumerState<SongList> createState() => _SongListState();
}

class _SongListState extends ConsumerState<SongList> {
  /// Paths of the selected songs; selecting is on while it's not empty.
  Set<String> _selected = {};

  /// Selecting via the select button, before any song is ticked.
  bool _selectMode = false;

  bool get _selecting => _selectMode || _selected.isNotEmpty;

  late final _scroll = widget.controller ?? ScrollController();

  // ponytail: one flag for all lists; a page opened over a selecting tab
  // resets it. Count lists if that ever shows.
  late final _selectingFlag = ref.read(selectingSongsProvider.notifier);

  /// Tells the tab bar after the frame, as providers can't change while
  /// widgets build.
  void _announce() {
    final selecting = _selecting;
    Future.microtask(() => _selectingFlag.set(selecting));
  }

  /// The rows' sliver, to find where a row is for the letter strip.
  final _rowsKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  /// The laptop's keys for selecting, as in a file manager: Esc stops,
  /// Ctrl+A selects every song. Only for the list on screen, and not while
  /// typing (Ctrl+A then selects the text).
  bool _onKey(KeyEvent event) {
    if (event is! KeyDownEvent || !mounted || !context.isWideLayout) {
      return false;
    }
    if (!TickerMode.valuesOf(context).enabled ||
        !(ModalRoute.of(context)?.isCurrent ?? true)) {
      return false;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape && _selecting) {
      _clearSelection();
      return true;
    }
    if (key == LogicalKeyboardKey.keyA &&
        HardwareKeyboard.instance.isControlPressed &&
        widget.songs.isNotEmpty) {
      final focus = FocusManager.instance.primaryFocus?.context;
      final typing =
          focus != null &&
          (focus.widget is EditableText ||
              focus.findAncestorWidgetOfExactType<EditableText>() != null);
      if (typing) return false;
      _selectAll(true);
      _announce();
      return true;
    }
    return false;
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    if (_selecting) Future.microtask(() => _selectingFlag.set(false));
    if (widget.controller == null) _scroll.dispose();
    super.dispose();
  }

  /// Scrolls to the first song under [letter], or under the nearest letter
  /// that has songs.
  void _jumpTo(String letter) {
    final letterOf = widget.letterOf;
    final rows = _rowsKey.currentContext?.findRenderObject();
    if (letterOf == null || rows is! RenderSliverFixedExtentBoxAdaptor) return;

    final first = <String, int>{};
    for (final (index, song) in widget.songs.indexed) {
      first.putIfAbsent(letterOf(song), () => index);
    }
    final at = stripLetters.indexOf(letter);
    int? index;
    for (
      var distance = 0;
      index == null && distance < stripLetters.length;
      distance++
    ) {
      for (final i in [at + distance, at - distance]) {
        if (i >= 0 && i < stripLetters.length) {
          index ??= first[stripLetters[i]];
        }
      }
    }
    if (index == null) return;

    // The pinned top bar covers the top of the list.
    final pinned = widget.title == null ? 0 : _topBarHeight(context);
    final position = _scroll.position;
    position.jumpTo(
      (rows.constraints.precedingScrollExtent +
              index * (rows.itemExtent ?? 0) -
              pinned)
          .clamp(position.minScrollExtent, position.maxScrollExtent),
    );
  }

  static double _topBarHeight(BuildContext context) =>
      MediaQuery.paddingOf(context).top + kToolbarHeight;

  /// The last song clicked, where a Shift+click range starts.
  String? _anchor;

  /// A table row clicked: Ctrl adds or removes it, Shift selects from the
  /// last one clicked, as in a file manager; otherwise [plain].
  void _click(Song song, VoidCallback plain) {
    final keys = HardwareKeyboard.instance;
    final songs = widget.songs;
    final from = _anchor == null
        ? -1
        : songs.indexWhere((s) => s.path == _anchor);
    if (keys.isShiftPressed && from >= 0) {
      final to = songs.indexOf(song);
      final (a, b) = from < to ? (from, to) : (to, from);
      setState(() {
        _selected = {
          ..._selected,
          for (final s in songs.sublist(a, b + 1)) s.path,
        };
      });
      _announce();
    } else if (keys.isControlPressed || keys.isShiftPressed || _selecting) {
      _anchor = song.path;
      _toggle(song);
    } else {
      _anchor = song.path;
      plain();
    }
  }

  void _toggle(Song song) {
    setState(() {
      _selected = _selected.contains(song.path)
          ? ({..._selected}..remove(song.path))
          : {..._selected, song.path};
    });
    _announce();
  }

  void _startSelecting() {
    setState(() => _selectMode = true);
    _announce();
  }

  void _clearSelection() {
    setState(() {
      _selected = {};
      _selectMode = false;
    });
    _announce();
  }

  void _selectAll(bool all) {
    setState(() {
      _selectMode = true;
      _selected = all ? {for (final song in widget.songs) song.path} : {};
    });
  }

  @override
  void didUpdateWidget(SongList oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Drop selected songs that left the list (e.g. after hiding them).
    final paths = {for (final song in widget.songs) song.path};
    if (_selected.any((path) => !paths.contains(path))) {
      _selected = _selected.intersection(paths);
      _announce();
    }
  }

  @override
  Widget build(BuildContext context) {
    final songs = widget.songs;
    final currentSong = ref.watch(currentSongProvider).value;
    final isPlaying = ref.watch(playerStateProvider).value?.playing ?? false;

    // A wide window lists songs as a table, like desktop music apps.
    final table = context.isWideLayout;
    // An empty column reads like a broken one: Plays shows once played.
    final showPlays = songs.any((song) => song.playCount > 0);
    // Downloads often have no album: the column shows once one has.
    final showAlbum = showAlbumColumn(songs);
    Widget list = CustomScrollView(
      controller: _scroll,
      slivers: [
        if (widget.title != null)
          // Songs scroll under it, blurred.
          SliverAppBar(
            pinned: true,
            title: Text(widget.title!),
            actions: widget.appBarActions,
            backgroundColor: Colors.transparent,
            flexibleSpace: const Glass(),
          ),
        if (widget.header case final header?) SliverToBoxAdapter(child: header),
        if (_selecting)
          // Stays at the top while scrolling, so its buttons are in reach.
          PinnedHeaderSliver(
            child: Material(
              color: context.colors.surface,
              // Opens out and slides down into place once, when selecting
              // starts, instead of popping in.
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: 1),
                duration: context.motion(const Duration(milliseconds: 300)),
                curve: Curves.easeOutCubic,
                builder: (context, t, child) => ClipRect(
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    heightFactor: t,
                    child: Opacity(
                      opacity: t,
                      child: FractionalTranslation(
                        translation: Offset(0, (t - 1) * 0.4),
                        child: child,
                      ),
                    ),
                  ),
                ),
                child: _SelectionHeader(
                  count: _selected.length,
                  allSelected:
                      songs.isNotEmpty && _selected.length == songs.length,
                  onDone: _clearSelection,
                  onSelectAll: _selectAll,
                  selected: table
                      ? [
                          for (final song in songs)
                            if (_selected.contains(song.path)) song,
                        ]
                      : null,
                ),
              ),
            ),
          )
        else if (songs.isNotEmpty && widget.showPlayAll)
          SliverToBoxAdapter(
            child: PlayAllBar(
              songs: songs,
              from: widget.from ?? widget.title,
              title: widget.countLabel,
              scanning: widget.scanning,
              actions: [
                ...widget.listActions,
                IconButton(
                  // The laptop also selects with Ctrl or Shift and a click.
                  tooltip: table
                      ? 'Select songs (or Ctrl+click, Shift+click, Ctrl+A)'
                      : 'Select songs',
                  icon: const Icon(Icons.checklist_rounded),
                  onPressed: _startSelecting,
                ),
              ],
            ),
          ),
        if (table && songs.isNotEmpty)
          SliverToBoxAdapter(
            child: SongTableHeader(
              sort: widget.sort,
              onSort: widget.onSort,
              showPlays: showPlays,
              showAlbum: showAlbum,
            ),
          ),
        if (songs.isEmpty && widget.empty != null)
          SliverFillRemaining(hasScrollBody: false, child: widget.empty)
        else
          // All rows have the same height; measuring one keeps scrolling
          // smooth in libraries with hundreds of songs.
          SliverEnter(
            enabled: widget.enter,
            sliver: SliverPrototypeExtentList(
              key: _rowsKey,
              prototypeItem: songs.isEmpty
                  ? const SizedBox.shrink()
                  : table
                  ? SongTableRow(
                      song: songs.first,
                      showPlays: showPlays,
                      showAlbum: showAlbum,
                    )
                  : SongTile(song: songs.first),
              delegate: SliverChildBuilderDelegate(childCount: songs.length, (
                context,
                index,
              ) {
                final song = songs[index];
                final selected = _selected.contains(song.path);
                final trailing = _selecting
                    ? (table ? SelectCheck(checked: selected) : null)
                    : SongMoreButton(song: song);
                return Material(
                  color: selected
                      ? context.colors.primary.withValues(alpha: 0.15)
                      : Colors.transparent,
                  child: SongRightClick(
                    song: song,
                    child: table
                        ? SongTableRow(
                            song: song,
                            index: index,
                            isCurrent: song == currentSong,
                            isPlaying: isPlaying,
                            onTap: () => _click(
                              song,
                              () => playSongs(
                                context,
                                ref,
                                songs,
                                index,
                                from: widget.from ?? widget.title,
                              ),
                            ),
                            onLongPress: () => _toggle(song),
                            trailing: trailing,
                            showPlays: showPlays,
                            showAlbum: showAlbum,
                            onFavorite: () => ref
                                .read(songRepositoryProvider)
                                .setFavorite(song.path, !song.isFavorite),
                          )
                        : SongTile(
                            song: song,
                            number: widget.numbered ? index + 1 : null,
                            isCurrent: song == currentSong,
                            isPlaying: isPlaying,
                            onTap: _selecting
                                ? () => _toggle(song)
                                : () => playSongs(
                                    context,
                                    ref,
                                    songs,
                                    index,
                                    from: widget.from ?? widget.title,
                                  ),
                            onLongPress: () => _toggle(song),
                            checked: _selecting ? selected : null,
                            trailing: trailing,
                          ),
                  ),
                );
              }),
            ),
          ),
        if (widget.footer case final footer?) SliverToBoxAdapter(child: footer),
        // Room to scroll the last song out from under the floating player,
        // or the action bar while selecting.
        SliverToBoxAdapter(
          child: SizedBox(
            height:
                MediaQuery.paddingOf(context).bottom +
                (_selecting && !table ? _SelectionActions.height + 16 : 0),
          ),
        ),
      ],
    );
    list = widget.letterOf == null
        ? Scrollbar(controller: _scroll, interactive: true, child: list)
        : LetterScroller(
            top: widget.title == null ? 0 : _topBarHeight(context),
            onLetter: _jumpTo,
            child: list,
          );
    if (widget.onRefresh case final onRefresh?) {
      list = RefreshIndicator(onRefresh: onRefresh, child: list);
    }

    return PopScope(
      // Back leaves selecting instead of the screen.
      canPop: !_selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _clearSelection();
      },
      child: Stack(
        children: [
          list,
          // Where the tab bar was, in thumb reach, with labels. The
          // laptop has them in the header instead.
          if (_selecting && !table)
            Positioned(
              left: 8,
              right: 8,
              bottom: 8,
              child: SafeArea(
                top: false,
                // Rises into place instead of popping in.
                child: TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: 1),
                  duration: context.motion(const Duration(milliseconds: 300)),
                  curve: Curves.easeOutCubic,
                  builder: (context, t, child) => Opacity(
                    opacity: t,
                    child: FractionalTranslation(
                      translation: Offset(0, (1 - t) * 0.6),
                      child: child,
                    ),
                  ),
                  child: _SelectionActions(
                    selected: [
                      for (final song in songs)
                        if (_selected.contains(song.path)) song,
                    ],
                    onDone: _clearSelection,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The ⋮ button that opens a song's actions.
class SongMoreButton extends ConsumerWidget {
  const SongMoreButton({
    super.key,
    required this.song,
    this.onRemoveFromPlaylist,
  });

  final Song song;

  /// Inside a playlist: adds "Remove from playlist" to the menu.
  final VoidCallback? onRemoveFromPlaylist;

  @override
  Widget build(BuildContext context, WidgetRef ref) => IconButton(
    tooltip: 'More',
    icon: const Icon(Icons.more_vert_rounded),
    onPressed: () => showSongActions(
      context,
      ref,
      song,
      onRemoveFromPlaylist: onRemoveFromPlaylist,
    ),
  );
}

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

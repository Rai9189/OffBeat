import 'package:flutter/foundation.dart';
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

part 'song_list/bars.dart';
part 'song_list/selection.dart';
part 'song_list/table.dart';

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
    this.floatingHeader,
    this.keepFloatingHeader = false,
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

  /// Part of the top bar, under the title: scrolls away with the list and
  /// slides back in as soon as it is scrolled back a little, wherever the
  /// list is (e.g. the Library's search field). Needs a [title].
  final Widget? floatingHeader;

  /// Keeps [floatingHeader] open on a laptop, e.g. a search with text.
  final bool keepFloatingHeader;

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

  /// The letter of the song at the top of the list, under the top bar.
  String? _letterAtTop() {
    final letterOf = widget.letterOf;
    final rows = _rowsKey.currentContext?.findRenderObject();
    final songs = widget.songs;
    if (letterOf == null ||
        songs.isEmpty ||
        rows is! RenderSliverFixedExtentBoxAdaptor) {
      return null;
    }
    final pinned = widget.title == null ? 0 : _topBarHeight(context);
    return letterOf(
      songs[songAtOffset(
        _scroll.offset + pinned - rows.constraints.precedingScrollExtent,
        rows.itemExtent ?? 0,
        songs.length,
      )],
    );
  }

  /// On the laptop, the letter at the top while the scroll bar is dragged
  /// (there it has no letter strip: a mouse drags the scroll bar instead).
  String? _dragLetter;

  bool _onScroll(ScrollNotification notification) {
    if (notification.depth > 0) return false;
    // Only a drag, the scroll bar's: the mouse wheel brings no details.
    if (notification is ScrollUpdateNotification &&
        notification.dragDetails != null) {
      final letter = _letterAtTop();
      if (letter != _dragLetter) setState(() => _dragLetter = letter);
    } else if (notification is ScrollEndNotification && _dragLetter != null) {
      setState(() => _dragLetter = null);
    }
    return false;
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
          if (widget.floatingHeader case final search?)
            SearchSliverAppBar(
              title: Text(widget.title!),
              actions: widget.appBarActions,
              search: search,
              keepSearch: widget.keepFloatingHeader,
            )
          else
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
    // The letter strip is for a thumb; on the laptop it sat on the scroll
    // bar, so there the scroll bar shows the letter while dragged.
    list = widget.letterOf == null
        ? Scrollbar(controller: _scroll, interactive: true, child: list)
        : defaultTargetPlatform != TargetPlatform.android
        ? Stack(
            children: [
              NotificationListener<ScrollNotification>(
                onNotification: _onScroll,
                child: Scrollbar(
                  controller: _scroll,
                  interactive: true,
                  child: list,
                ),
              ),
              if (_dragLetter case final letter?)
                Center(child: LetterBubble(letter)),
            ],
          )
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

/// The index of the song row at [offset] into rows of [extent] each, one
/// of [count].
@visibleForTesting
int songAtOffset(double offset, double extent, int count) =>
    extent <= 0 ? 0 : (offset / extent).floor().clamp(0, count - 1);

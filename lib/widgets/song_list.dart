import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';

import '../core/theme.dart';
import '../models/song.dart';
import '../providers/player_provider.dart';
import 'glass.dart';
import 'letter_scroller.dart';
import 'song_actions.dart';
import 'song_tile.dart';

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
  });

  final List<Song> songs;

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

  final _scroll = ScrollController();

  /// The rows' sliver, to find where a row is for the letter strip.
  final _rowsKey = GlobalKey();

  @override
  void dispose() {
    _scroll.dispose();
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

  void _toggle(Song song) => setState(() {
    _selected = _selected.contains(song.path)
        ? ({..._selected}..remove(song.path))
        : {..._selected, song.path};
  });

  void _clearSelection() => setState(() {
    _selected = {};
    _selectMode = false;
  });

  @override
  void didUpdateWidget(SongList oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Drop selected songs that left the list (e.g. after hiding them).
    final paths = {for (final song in widget.songs) song.path};
    if (_selected.any((path) => !paths.contains(path))) {
      _selected = _selected.intersection(paths);
    }
  }

  @override
  Widget build(BuildContext context) {
    final songs = widget.songs;
    final currentSong = ref.watch(currentSongProvider).value;
    final isPlaying = ref.watch(playerStateProvider).value?.playing ?? false;

    Widget list = CustomScrollView(
      controller: _scroll,
      slivers: [
        if (widget.title != null)
          // Songs scroll under it, blurred.
          SliverAppBar(
            pinned: true,
            title: Text(widget.title!),
            backgroundColor: Colors.transparent,
            flexibleSpace: const Glass(),
          ),
        if (widget.header case final header?) SliverToBoxAdapter(child: header),
        if (_selecting)
          // Stays at the top while scrolling, so its buttons are in reach.
          PinnedHeaderSliver(
            child: Material(
              color: context.colors.surface,
              // Slides down into place once, when selecting starts.
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: 1),
                duration: context.motion(const Duration(milliseconds: 200)),
                curve: Curves.easeOutCubic,
                builder: (context, t, child) => Opacity(
                  opacity: t,
                  child: FractionalTranslation(
                    translation: Offset(0, (t - 1) * 0.3),
                    child: child,
                  ),
                ),
                child: _SelectionBar(
                  selected: [
                    for (final song in songs)
                      if (_selected.contains(song.path)) song,
                  ],
                  onDone: _clearSelection,
                ),
              ),
            ),
          )
        else if (songs.isNotEmpty)
          SliverToBoxAdapter(
            child: PlayAllBar(
              songs: songs,
              title: widget.countLabel,
              scanning: widget.scanning,
              actions: [
                ...widget.listActions,
                IconButton(
                  tooltip: 'Select songs',
                  icon: const Icon(Icons.checklist_rounded),
                  onPressed: () => setState(() => _selectMode = true),
                ),
              ],
            ),
          ),
        if (songs.isEmpty && widget.empty != null)
          SliverFillRemaining(hasScrollBody: false, child: widget.empty)
        else
          // All rows have the same height; measuring one keeps scrolling
          // smooth in libraries with hundreds of songs.
          SliverPrototypeExtentList(
            key: _rowsKey,
            prototypeItem: songs.isEmpty
                ? const SizedBox.shrink()
                : SongTile(song: songs.first),
            delegate: SliverChildBuilderDelegate(childCount: songs.length, (
              context,
              index,
            ) {
              final song = songs[index];
              final selected = _selected.contains(song.path);
              return Material(
                color: selected
                    ? context.colors.primary.withValues(alpha: 0.15)
                    : Colors.transparent,
                child: SongRightClick(
                  song: song,
                  child: SongTile(
                    song: song,
                    isCurrent: song == currentSong,
                    isPlaying: isPlaying,
                    onTap: _selecting
                        ? () => _toggle(song)
                        : () => playSongs(context, ref, songs, index),
                    onLongPress: () => _toggle(song),
                    trailing: _selecting
                        ? Checkbox(
                            value: selected,
                            onChanged: (_) => _toggle(song),
                          )
                        : SongMoreButton(song: song),
                  ),
                ),
              );
            }),
          ),
        if (widget.footer case final footer?) SliverToBoxAdapter(child: footer),
        // Room to scroll the last song out from under the floating player.
        SliverToBoxAdapter(
          child: SizedBox(height: MediaQuery.paddingOf(context).bottom),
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
      child: list,
    );
  }
}

/// The ⋮ button that opens a song's actions.
class SongMoreButton extends ConsumerWidget {
  const SongMoreButton({super.key, required this.song});

  final Song song;

  @override
  Widget build(BuildContext context, WidgetRef ref) => IconButton(
    tooltip: 'More',
    icon: const Icon(Icons.more_vert_rounded),
    onPressed: () => showSongActions(context, ref, song),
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
  });

  final List<Song> songs;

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
                          'Scanning…',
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
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                    backgroundColor: context.colors.surfaceContainerHigh,
                    foregroundColor: context.colors.onSurface,
                  ),
                  onPressed: () =>
                      ref.read(audioHandlerProvider).shuffleAll(songs),
                  icon: const Icon(Icons.shuffle_rounded),
                  label: const Text('Shuffle'),
                ),
              ),
              const SizedBox(width: 12),
              // The main action, so it gets the accent.
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                  ),
                  onPressed: () =>
                      ref.read(audioHandlerProvider).playAll(songs),
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: const Text('Play'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Replaces [PlayAllBar] while songs are selected.
class _SelectionBar extends ConsumerWidget {
  const _SelectionBar({required this.selected, required this.onDone});

  final List<Song> selected;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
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

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Cancel',
            icon: const Icon(Icons.close_rounded),
            onPressed: onDone,
          ),
          Expanded(
            child: Text(
              '${selected.length} selected',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          IconButton(
            tooltip: 'Play next',
            icon: const Icon(Icons.queue_play_next_rounded),
            onPressed: run((songs) => playNext(context, ref, songs)),
          ),
          IconButton(
            tooltip: 'Add to queue',
            icon: const Icon(Icons.add_to_queue_rounded),
            onPressed: run((songs) => addToQueue(context, ref, songs)),
          ),
          IconButton(
            tooltip: 'Add to playlist',
            icon: const Icon(Icons.playlist_add_rounded),
            onPressed: run((songs) => showAddToPlaylist(context, ref, songs)),
          ),
          IconButton(
            tooltip: 'Hide',
            icon: const Icon(Icons.visibility_off_rounded),
            onPressed: run((songs) => hideSongs(context, ref, songs)),
          ),
          IconButton(
            tooltip: 'Delete from device',
            icon: const Icon(Icons.delete_outline_rounded),
            onPressed: run((songs) => deleteSongs(context, ref, songs)),
          ),
        ],
      ),
    );
  }
}

/// Plays [songs] as the queue from [index]; shows a snackbar when the file
/// can't be played.
Future<void> playSongs(
  BuildContext context,
  WidgetRef ref,
  List<Song> songs,
  int index,
) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await ref.read(audioHandlerProvider).playQueue(songs, index);
  } on PlayerException {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text("Can't play ${songs[index].title}")),
      );
  }
}

/// Opens a song's ⋮ menu with a right click, where the pointer is, as
/// desktop apps do.
class SongRightClick extends ConsumerWidget {
  const SongRightClick({super.key, required this.song, required this.child});

  final Song song;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) => GestureDetector(
    onSecondaryTapUp: (details) =>
        showSongActions(context, ref, song, at: details.globalPosition),
    child: child,
  );
}

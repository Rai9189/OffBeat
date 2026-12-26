part of '../edit_song_screen.dart';

/// Marks the route with [song]'s Lyrics page, as its arguments. Not as its
/// name: Flutter reads that as a web address, and a Windows path isn't one.
String lyricsPageName(Song song) => 'lyrics ${song.path}';

/// What the Lyrics page's ⋮ menu takes away, leaving the rest.
enum _LyricsRemoval {
  translation('Remove translation', Icons.translate_rounded, null),
  romaji('Remove my romaji', Icons.abc_rounded, 'Back to the automatic romaji'),
  all('Remove all lyrics', Icons.delete_outline_rounded, null);

  const _LyricsRemoval(this.label, this.icon, this.detail);

  final String label;
  final IconData icon;
  final String? detail;
}

/// The Lyrics row and the pages it opens: view, sync, translate.
extension _LyricsRows on _EditSongScreenState {
  /// "Synced · 42 lines", "Plain · 12 lines" or "None".
  String _lyricsSummary() {
    final lines = [
      for (final line in _lyrics.text.split('\n'))
        if (line.trim().isNotEmpty) line,
    ];
    if (lines.isEmpty) return 'None, tap to add or search';
    final synced = lines.any(_lrcTime.hasMatch);
    final count = '${lines.length} ${lines.length == 1 ? 'line' : 'lines'}';
    return '${synced ? 'Synced' : 'Plain'} · $count';
  }

  static final _lrcTime = RegExp(r'^\s*\[\d+:\d+');

  /// Lines alternate with their translation: sorted here, or opened that
  /// way (sorted before, or pasted like that).
  bool get _alternatingNow => _alternating || looksSorted(_lyrics.text);

  /// Lyrics get a page of their own, with room to read and type.
  Future<void> _openLyrics() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      settings: RouteSettings(arguments: lyricsPageName(_song)),
      builder: (context) => SongPage(
        title: 'Lyrics',
        song: _song,
        actions: [
          TextButton.icon(
            onPressed: _searchLyrics,
            icon: const Icon(Icons.manage_search_rounded),
            label: const Text('Search'),
          ),
          PopupMenuButton<_LyricsRemoval>(
            tooltip: 'Remove…',
            icon: const Icon(Icons.more_vert_rounded),
            onSelected: _remove,
            // Worked out when opened: only what these lyrics have.
            itemBuilder: (_) {
              final options = _removals();
              if (options.isEmpty) {
                return const [
                  PopupMenuItem(
                    enabled: false,
                    child: Text('Nothing to remove'),
                  ),
                ];
              }
              return [
                for (final option in options)
                  PopupMenuItem(
                    value: option,
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(option.icon),
                      title: Text(option.label),
                      subtitle: option.detail == null
                          ? null
                          : Text(option.detail!),
                    ),
                  ),
              ];
            },
          ),
          const SizedBox(width: 4),
        ],
        // Keeps the buttons above Android's back/home bar.
        body: SafeArea(
          top: false,
          // A readable column on the laptop, not the whole window.
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 820),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: Column(
                  children: [
                    // Lyrics pasted with romaji or a translation mixed
                    // in: offer to sort them out, line by line.
                    _MixedOffer(
                      lyrics: _lyrics,
                      // Already sorted: lines alternating with their
                      // translation look mixed, but aren't.
                      sorted: () => _alternatingNow,
                      onSort: _sortLines,
                    ),
                    Expanded(
                      child: TextField(
                        controller: _lyrics,
                        // Empty: ready to paste into at once.
                        autofocus: _lyrics.text.isEmpty,
                        expands: true,
                        maxLines: null,
                        textAlignVertical: TextAlignVertical.top,
                        decoration: InputDecoration(
                          hintText: 'Paste or type the lyrics',
                          helperText: _loadedLyrics.lrcPath == null
                              ? 'Saved inside the song file. To add a translation, '
                                    'give it the same time as its line.'
                              : 'Saved to ${p.basename(_loadedLyrics.lrcPath!)}',
                          helperMaxLines: 2,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    // Sync, and once synced, nudge all lines when they run early
                    // or late.
                    ListenableBuilder(
                      listenable: _lyrics,
                      builder: (context, _) {
                        final synced = parseLrc(_lyrics.text).isNotEmpty;
                        void shift(int millis) => _lyrics.text = shiftLrc(
                          _lyrics.text,
                          Duration(milliseconds: millis),
                        );
                        final sync = FilledButton.tonalIcon(
                          onPressed: _lyrics.text.trim().isEmpty
                              ? null
                              : _syncLyrics,
                          icon: const Icon(Icons.timer_outlined),
                          label: Text(synced ? 'Sync again' : 'Sync lyrics'),
                        );
                        // Shorter names on a phone, so they fit.
                        final named = context.isWideLayout;
                        Widget tool(
                          String label,
                          String short,
                          IconData icon,
                          VoidCallback? onPressed,
                        ) => named
                            ? OutlinedButton.icon(
                                icon: Icon(icon),
                                label: Text(label),
                                onPressed: onPressed,
                              )
                            : Tooltip(
                                message: label,
                                child: OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                    ),
                                  ),
                                  icon: Icon(icon, size: 18),
                                  label: Text(short),
                                  onPressed: onPressed,
                                ),
                              );
                        final empty = _lyrics.text.trim().isEmpty;
                        final tools = [
                          tool(
                            'Add translation',
                            'Translation',
                            Icons.translate_rounded,
                            empty ? null : _addTranslation,
                          ),
                          // Romaji only mean something for another script.
                          if (hasForeignScript([_lyrics.text]))
                            tool(
                              'Add romaji',
                              'Romaji',
                              Icons.abc_rounded,
                              _addRomaji,
                            ),
                          // Always there for plain lyrics, in case the
                          // card above didn't spot a mix.
                          if (!synced)
                            tool(
                              'Sort lines',
                              'Sort lines',
                              Icons.format_list_numbered_rounded,
                              empty ? null : _sortLines,
                            ),
                          // Kept side by side when the row wraps.
                          if (synced)
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              spacing: 4,
                              children: [
                                for (final (millis, label, says) in const [
                                  (-500, '−0.5s', 'All lines 0.5 s earlier'),
                                  (500, '+0.5s', 'All lines 0.5 s later'),
                                ])
                                  Tooltip(
                                    message: says,
                                    child: OutlinedButton(
                                      style: named
                                          ? null
                                          : OutlinedButton.styleFrom(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 8,
                                                  ),
                                            ),
                                      onPressed: () => shift(millis),
                                      child: Text(label),
                                    ),
                                  ),
                              ],
                            ),
                        ];
                        // The laptop: one row, the button its own size (full
                        // width is too far to scan). The phone: the button
                        // full width, the tools under it, as one row squeezed
                        // its label into a column of letters.
                        // Wraps in a narrow window instead of overflowing.
                        if (named) {
                          return Wrap(
                            spacing: 4,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: sync,
                              ),
                              ...tools,
                            ],
                          );
                        }
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: 8,
                          children: [
                            sync,
                            Wrap(
                              alignment: WrapAlignment.center,
                              spacing: 4,
                              children: tools,
                            ),
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  /// Opens the tap-to-sync page; its result replaces the lyrics.
  Future<void> _syncLyrics() async {
    final lrc = await Navigator.of(context).push(
      SyncLyricsScreen.route(_song, _lyrics.text, alternating: _alternatingNow),
    );
    if (lrc != null) _lyrics.text = lrc;
  }

  Future<void> _addTranslation() async {
    final lyrics = await Navigator.of(context)
        .push(AddTranslationScreen.route(_lyrics.text, song: _song));
    if (lyrics == null) return;
    _alternating = parseLrc(lyrics).isEmpty;
    _lyrics.text = lyrics;
  }

  /// Pasted romaji become each line's own; kept for the song right away
  /// (they aren't written into the file).
  Future<void> _addRomaji() async {
    final messenger = ScaffoldMessenger.of(context);
    final romaji = await Navigator.of(context)
        .push(AddRomajiScreen.route(_lyrics.text, song: _song));
    if (romaji == null || romaji.isEmpty || !mounted) return;
    await ref.read(romajiFixesProvider(_song.path).notifier).setAll(romaji);
    // Lines, not entries: a line sung twice is one entry.
    final lines = linesWithRomaji(_lyrics.text, romaji);
    messenger.showSnackBar(
      toast('Romaji added for $lines ${lines == 1 ? 'line' : 'lines'}'),
    );
  }

  /// Sorts pasted lines into lyrics, romaji and translation; keeps the
  /// lyrics (alternating with the translation, if any) and the romaji as
  /// each line's own, once the song is saved.
  Future<void> _sortLines() async {
    final sorted = await Navigator.of(context)
        .push(SortLinesScreen.route(_lyrics.text, song: _song));
    if (sorted == null || !mounted) return;
    _pendingRomaji = {...?_pendingRomaji, ...sorted.romaji};
    _alternating = sorted.translated;
    _lyrics.text = sorted.lyrics;
    final romaji = sorted.romaji.length;
    showToast(
      ScaffoldMessenger.of(context),
      romaji == 0
          ? 'Lines sorted. Save to keep them'
          : 'Lines sorted, romaji for $romaji '
                '${romaji == 1 ? 'line' : 'lines'}. Save to keep them',
    );
  }

  /// The lines of the lyrics with romaji of their own (Add romaji, Split,
  /// or a whole line fixed by hand), kept or waiting for Save.
  Set<String> _ownRomajiLines() {
    final fixes = {
      ...ref.read(romajiFixesProvider(_song.path)),
      ...?_pendingRomaji,
    };
    return {
      for (final verse in versesToTranslate(_lyrics.text))
        for (final line in verse)
          if (fixes.containsKey(line.trim())) line.trim(),
    };
  }

  /// What the ⋮ menu offers for the lyrics as they are now.
  List<_LyricsRemoval> _removals() {
    final text = _lyrics.text;
    if (text.trim().isEmpty) return const [];
    final translated =
        lyricTranslations(text) != null ||
        (_alternatingNow && parseLrc(text).isEmpty);
    return [
      if (translated) _LyricsRemoval.translation,
      if (_ownRomajiLines().isNotEmpty) _LyricsRemoval.romaji,
      _LyricsRemoval.all,
    ];
  }

  /// Takes [what] away, with Undo. Lyrics change in the box (kept on
  /// Save); own romaji are kept for the song right away, as Add romaji
  /// keeps them.
  Future<void> _remove(_LyricsRemoval what) async {
    final messenger = ScaffoldMessenger.of(context);
    final oldText = _lyrics.text;
    final oldAlternating = _alternating;
    void undoText() {
      _lyrics.text = oldText;
      _alternating = oldAlternating;
    }

    switch (what) {
      case _LyricsRemoval.translation:
        _lyrics.text = withoutTranslations(
          oldText,
          alternating: _alternatingNow,
        );
        _alternating = false;
        showToast(
          messenger,
          'Translation removed. Save to keep it',
          actionLabel: 'Undo',
          onAction: undoText,
        );
      case _LyricsRemoval.all:
        _lyrics.text = '';
        _alternating = false;
        showToast(
          messenger,
          'Lyrics removed. Save to keep it',
          actionLabel: 'Undo',
          onAction: undoText,
        );
      case _LyricsRemoval.romaji:
        final lines = _ownRomajiLines();
        final fixes = ref.read(romajiFixesProvider(_song.path).notifier);
        final kept = {
          for (final MapEntry(:key, :value)
              in ref.read(romajiFixesProvider(_song.path)).entries)
            if (lines.contains(key)) key: value,
        };
        final pending = _pendingRomaji;
        _pendingRomaji = pending == null
            ? null
            : {
                for (final MapEntry(:key, :value) in pending.entries)
                  if (!lines.contains(key)) key: value,
              };
        await fixes.removeAll(lines);
        showToast(
          messenger,
          'Romaji removed for ${lines.length} '
          '${lines.length == 1 ? 'line' : 'lines'}',
          actionLabel: 'Undo',
          onAction: () {
            _pendingRomaji = pending;
            fixes.setAll(kept);
          },
        );
    }
  }
}

/// The card offering to sort lyrics with romaji or a translation mixed in.
/// Checked a moment after typing stops, not on every key: a very long
/// paste takes a while to check.
class _MixedOffer extends StatefulWidget {
  const _MixedOffer({
    required this.lyrics,
    required this.sorted,
    required this.onSort,
  });

  final TextEditingController lyrics;
  final bool Function() sorted;
  final VoidCallback onSort;

  @override
  State<_MixedOffer> createState() => _MixedOfferState();
}

class _MixedOfferState extends State<_MixedOffer> {
  Timer? _wait;
  late bool _show = _check();
  String _checked = '';

  bool _check() {
    _checked = widget.lyrics.text;
    return !widget.sorted() && looksMixed(_checked);
  }

  void _changed() {
    if (widget.lyrics.text == _checked) return;
    _wait?.cancel();
    _wait = Timer(const Duration(milliseconds: 300), () {
      if (mounted) setState(() => _show = _check());
    });
  }

  @override
  void initState() {
    super.initState();
    widget.lyrics.addListener(_changed);
  }

  @override
  void dispose() {
    _wait?.cancel();
    widget.lyrics.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_show) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Card(
        margin: EdgeInsets.zero,
        child: ListTile(
          leading: const Icon(Icons.format_list_numbered_rounded),
          title: const Text(
            'These lyrics have romaji or a translation mixed in',
          ),
          subtitle: const Text(
            'Sort them: the romaji and translation show under each line',
          ),
          trailing: FilledButton.tonal(
            onPressed: widget.onSort,
            child: const Text('Sort'),
          ),
        ),
      ),
    );
  }
}

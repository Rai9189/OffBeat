part of '../edit_song_screen.dart';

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

  /// Lyrics get a page of their own, with room to read and type.
  void _openLyrics() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (context) => SongPage(
        title: 'Lyrics',
        song: _song,
        actions: [
          TextButton.icon(
            onPressed: _searchLyrics,
            icon: const Icon(Icons.manage_search_rounded),
            label: const Text('Search'),
          ),
          const SizedBox(width: 8),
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
                    Expanded(
                      child: TextField(
                        controller: _lyrics,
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
                        return Row(
                          spacing: 4,
                          children: [
                            // A full-width button on the phone; its own size on
                            // the laptop, where full width is too far to scan.
                            if (context.isWideLayout)
                              sync
                            else
                              Expanded(child: sync),
                            const SizedBox(width: 8),
                            IconButton.outlined(
                              tooltip: 'Add translation',
                              icon: const Icon(Icons.translate_rounded),
                              onPressed: _lyrics.text.trim().isEmpty
                                  ? null
                                  : _addTranslation,
                            ),
                            if (synced) ...[
                              Tooltip(
                                message: 'All lines 0.5 s earlier',
                                child: OutlinedButton(
                                  onPressed: () => shift(-500),
                                  child: const Text('−0.5s'),
                                ),
                              ),
                              Tooltip(
                                message: 'All lines 0.5 s later',
                                child: OutlinedButton(
                                  onPressed: () => shift(500),
                                  child: const Text('+0.5s'),
                                ),
                              ),
                            ],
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
      SyncLyricsScreen.route(_song, _lyrics.text, alternating: _alternating),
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
}

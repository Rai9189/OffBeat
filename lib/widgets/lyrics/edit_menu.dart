part of '../lyrics_view.dart';

/// The Edit button above the lyrics: what can be put right about them,
/// without going through the song's Edit page.
extension _EditMenu on _LyricsViewState {
  /// The line being sung, or the last one before a break; the first line
  /// before the singing starts. -1 without any words.
  int get _sungLine {
    for (var i = _current; i >= 0; i--) {
      if (_lines[i].text.isNotEmpty) return i;
    }
    return _lines.indexWhere((line) => line.text.isNotEmpty);
  }

  /// Plain lyrics where every second line is the translation.
  bool get _alternating => _lines.isEmpty && looksSorted(widget.lyrics.text);

  /// Lines with romaji of their own, not the automatic one.
  Map<String, String> _ownRomaji(String path) {
    final fixes = ref.read(romajiFixesProvider(path));
    return {for (final text in _texts) text.trim(): ?fixes[text.trim()]};
  }

  void _editMenu() {
    final path = widget.songPath!;
    final sung = _sungLine;
    final romaji = _ownRomaji(path);

    showGlassSheet<void>(
      context: context,
      builder: (sheet) {
        Widget action(
          IconData icon,
          String title,
          VoidCallback onTap, {
          required String subtitle,
          String? line,
        }) => ListTile(
          leading: Icon(icon),
          title: Text(title),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // One row: a long line doesn't push the rest out.
              if (line != null)
                Text(line, maxLines: 1, overflow: TextOverflow.ellipsis),
              Text(subtitle),
            ],
          ),
          onTap: () {
            Navigator.of(sheet).pop();
            onTap();
          },
        );

        // Scrolls where it doesn't fit: a phone on its side.
        return SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              action(
                Icons.manage_search_rounded,
                'Find other lyrics',
                _findOther,
                subtitle: 'When these are wrong',
              ),
              if (sung >= 0)
                action(
                  Icons.timer_outlined,
                  "Fix this line's timing",
                  () => _fixTiming(sung),
                  line: _lines[sung].text,
                  subtitle:
                      '${Platform.isAndroid ? 'Hold' : 'Right-click'} '
                      'any other line to fix that one',
                ),
              if (_translated || _alternating)
                action(
                  Icons.translate_rounded,
                  'Remove translation',
                  () => _saveTimes(
                    withoutTranslations(
                      widget.lyrics.text,
                      alternating: _alternating,
                    ),
                    'Translation removed',
                  ),
                  subtitle: 'The lyrics stay',
                ),
              if (romaji.isNotEmpty)
                action(
                  Icons.abc_rounded,
                  'Remove my romaji',
                  () => _removeRomaji(path, romaji),
                  subtitle: 'Back to the automatic romaji',
                ),
              action(
                Icons.edit_note_rounded,
                'Edit all lyrics',
                _editAll,
                subtitle: 'Type, paste, sync or translate',
              ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
  }

  Future<void> _removeRomaji(String path, Map<String, String> romaji) async {
    final messenger = ScaffoldMessenger.of(context);
    final fixes = ref.read(romajiFixesProvider(path).notifier);
    await fixes.removeAll(romaji.keys);
    showToast(
      messenger,
      'Romaji removed',
      actionLabel: 'Undo',
      onAction: () => fixes.setAll(romaji),
    );
  }

  void _editAll() {
    final song = ref.read(currentSongProvider).value;
    if (song == null || song.path != widget.songPath) return;
    // From the laptop's side panel it opens among the pages beside it.
    final pages =
        (widget.compact ? pagesNavigatorKey.currentState : null) ??
        Navigator.of(context);
    // Open there already: a second one over it would save over the first.
    var open = false;
    pages.popUntil((top) {
      open = top.settings.arguments == lyricsPageName(song);
      return true;
    });
    if (open) return;
    pages.push(EditSongScreen.route(song, openLyrics: true));
  }
}

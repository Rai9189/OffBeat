import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;
import 'dart:math' show max, min;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme.dart';
import '../core/utils/lrc_parser.dart';
import '../models/song.dart';
import '../providers/library_provider.dart';
import '../providers/lyrics_script_provider.dart';
import '../providers/player_provider.dart';
import '../providers/song_editor_provider.dart';
import '../providers/theme_provider.dart';
import '../screens/edit_song_screen.dart';
import '../services/cover_search.dart';
import '../services/lyrics_loader.dart';
import '../services/romanizer.dart';
import '../services/sort_lines.dart' show looksSorted;
import 'cover_art.dart';
import 'glass.dart';
import 'lyric_share_sheet.dart';
import 'lyrics_search_sheet.dart';
import 'player_shortcuts.dart' show pagesNavigatorKey;
import 'toast.dart';

part 'lyrics/edit_menu.dart';
part 'lyrics/lyrics_parts.dart';
part 'lyrics/no_lyrics.dart';
part 'lyrics/romaji_fix_sheet.dart';
part 'lyrics/romaji_hint.dart';
part 'lyrics/timing_sheet.dart';

/// What to say when lyrics couldn't be saved.
String _saveFailed(Object error) => error is WriteAccessDenied
    ? 'OffBeat needs "All files access"'
    : "Couldn't save the lyrics. The file may be in use.";

/// How bright a line is by its distance from the one being sung, and how
/// soft. Gentle near it, so the next lines can be read ahead; the last
/// entry is a floor for everything further, not zero.
const _falloffAlpha = [1.0, 0.74, 0.6, 0.48, 0.4, 0.34];
const _falloffBlur = [0.0, 1.0, 1.0, 1.7, 2.4];

/// Synced lyrics the way Apple Music shows them: big bold lines that wrap
/// rather than cut off, the one being sung near the top and the rest
/// falling away below it. Scrolling by hand lights every line up to read;
/// a few seconds after letting go it follows the song again. Tap a line to
/// jump there. Plain lyrics are shown as scrollable text.
class LyricsView extends ConsumerStatefulWidget {
  const LyricsView({
    super.key,
    required this.lyrics,
    this.songPath,
    this.compact = false,
  });

  final Lyrics lyrics;

  /// Smaller lines, for a narrow side panel.
  final bool compact;

  /// The song the lyrics belong to, for readings fixed by hand in its
  /// romaji.
  final String? songPath;

  @override
  ConsumerState<LyricsView> createState() => _LyricsViewState();
}

class _LyricsViewState extends ConsumerState<LyricsView> {
  final _scroll = ScrollController();
  late final List<LyricLine> _lines = widget.lyrics.lines;
  late final _keys = [for (final _ in _lines) GlobalKey()];
  int _current = -1;

  /// Scrolled by hand: every line lit, nothing follows the song.
  bool _browsing = false;
  Timer? _resume;

  /// Brings the sung line back once lines have their new heights.
  Timer? _settle;

  /// The words of each line (or of each row, for plain lyrics).
  late final List<String> _texts = _lines.isEmpty
      ? widget.lyrics.text.split('\n')
      : [for (final line in _lines) line.text];

  /// Written in a script that can be romanized (Japanese, Korean, ...).
  late final bool _foreign = hasForeignScript(_texts);

  /// Some lines carry a translation (a second line at the same time).
  late final bool _translated = _lines.any((l) => l.translation != null);

  /// Japanese written in Latin letters: the original script may be found.
  late final bool _romaji =
      widget.songPath != null && !_foreign && looksLikeRomaji(_texts);

  /// Replaces the lyrics with others found online; their translation comes
  /// along when it fits. With [original], only ones in the song's own script
  /// show, to replace romaji. Undo puts the old ones back.
  Future<void> _findOther({bool original = false}) async {
    final song = ref.read(currentSongProvider).value;
    if (song == null || song.path != widget.songPath) return;
    final messenger = ScaffoldMessenger.of(context);
    final editor = ref.read(songEditorProvider);
    final old = widget.lyrics;
    final picked = await showLyricsSearch(
      context,
      searchQuery(
        song.artist == Song.unknownArtist ? '' : song.artist,
        song.title,
      ),
      songDuration: song.duration,
      original: original,
    );
    if (picked == null || !mounted) return;
    final change = await replaceLyrics(context, old: old.text, picked: picked);
    if (change == null) return;
    const failed = _saveFailed;
    final done = original ? 'Original lyrics saved' : 'Lyrics replaced';
    try {
      final saved = await editor.saveLyrics(
        song,
        change.text,
        lrcPath: old.lrcPath,
      );
      messenger.showSnackBar(
        toast(
          change.droppedTranslation
              ? '$done. Add the translation again in Edit › Edit all lyrics.'
              : done,
          actionLabel: 'Undo',
          onAction: () => editor
              .saveLyrics(saved, old.text, lrcPath: old.lrcPath)
              .catchError((Object error) {
                messenger.showSnackBar(toast(failed(error)));
                return saved;
              }),
        ),
      );
    } catch (error) {
      messenger.showSnackBar(toast(failed(error)));
    }
  }

  /// Translations show under their lines until switched off here.
  bool _showTranslation = true;

  /// [_texts] in Latin letters, once worked out (it takes a moment the first
  /// time: the Japanese dictionary loads).
  List<String>? _roman;

  /// The fixed readings [_roman] is (being) worked out with.
  Map<String, String>? _romanFor;

  void _romanize(Map<String, String> fixes) {
    if (!_foreign || identical(fixes, _romanFor)) return;
    _romanFor = fixes;
    romanize(_texts, fixes: fixes, store: ref.read(readingStoreProvider)).then((
      roman,
    ) {
      if (mounted && identical(fixes, _romanFor)) {
        setState(() => _roman = roman);
      }
    });
  }

  Map<String, String> get _fixes => widget.songPath == null
      ? const {}
      : ref.watch(romajiFixesProvider(widget.songPath!));

  /// What line [index] shows as its words, and under them, by [script].
  (String, String?) _shown(int index, LyricsScript script) {
    final text = _texts[index];
    final roman = _roman?[index];
    if (script == LyricsScript.original || roman == null || roman == text) {
      return (text, null);
    }
    return script == LyricsScript.romanized ? (roman, null) : (text, roman);
  }

  @override
  void dispose() {
    _resume?.cancel();
    _settle?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  /// Brings line [index] to just below the top, where the eye starts.
  void _follow(int index) {
    if (_browsing || index < 0) return;
    final line = _keys[index].currentContext;
    if (line == null) return;
    Scrollable.ensureVisible(
      line,
      alignment: 0.12,
      duration: context.motion(const Duration(milliseconds: 600)),
      curve: Curves.easeOutCubic,
    );
  }

  bool _onScroll(ScrollNotification notification) {
    if (notification is UserScrollNotification &&
        notification.direction != ScrollDirection.idle) {
      _resume?.cancel();
      if (!_browsing) setState(() => _browsing = true);
    } else if (notification is ScrollEndNotification && _browsing) {
      _resume?.cancel();
      _resume = Timer(const Duration(seconds: 3), () {
        if (!mounted) return;
        setState(() => _browsing = false);
        WidgetsBinding.instance.addPostFrameCallback((_) => _follow(_current));
      });
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final script = ref.watch(lyricsScriptProvider);
    final fixes = _fixes;
    if (script != LyricsScript.original) _romanize(fixes);
    // Lines change height when what they show changes; bring the sung line
    // back where it was.
    final view = (script, _showTranslation, _roman);
    if (view != _view) {
      _view = view;
      // After the lines have eased to their new heights (_Line._switch).
      _settle?.cancel();
      _settle = Timer(context.motion(_Line._switch), () => _follow(_current));
    }
    final content = _lines.isEmpty ? _plain(context, script) : _synced(script);
    final path = widget.songPath;
    final hint =
        _romaji &&
        path != null &&
        !ref.watch(romajiHintOffProvider).contains(path);
    if (path == null && !_foreign && !_translated) return content;
    // Edit, then original, romanized or both, and the translation: only
    // offered for lyrics that have them.
    // A row of its own above the lines, so it never covers one.
    return Column(
      children: [
        if (hint) ...[
          _RomajiHint(
            onFind: () => _findOther(original: true),
            onClose: () =>
                ref.read(romajiHintOffProvider.notifier).hide([path]),
          ),
          const SizedBox(height: 8),
        ],
        SizedBox(
          width: double.infinity,
          // Large text on a narrow phone: the pills go under Edit.
          child: Wrap(
            alignment: path == null
                ? WrapAlignment.end
                : WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (path != null)
                TextButton.icon(
                  onPressed: _editMenu,
                  style: TextButton.styleFrom(
                    foregroundColor: context.colors.onSurface,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: const Text('Edit'),
                ),
              if (_foreign || _translated)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_foreign)
                      _Pill(
                        selected: LyricsScript.values.indexOf(script),
                        segments: [
                          for (final (option, label) in const [
                            (LyricsScript.original, 'あ'),
                            (LyricsScript.romanized, 'A'),
                            (LyricsScript.both, 'あA'),
                          ])
                            (
                              label: label,
                              tooltip: option.label,
                              onTap: () => ref
                                  .read(lyricsScriptProvider.notifier)
                                  .set(option),
                            ),
                        ],
                      ),
                    if (_foreign && _translated) const SizedBox(width: 8),
                    if (_translated)
                      _Pill(
                        selected: _showTranslation ? 0 : null,
                        segments: [
                          (
                            label: '文A',
                            tooltip: _showTranslation
                                ? 'Hide translation'
                                : 'Show translation',
                            onTap: () => setState(
                              () => _showTranslation = !_showTranslation,
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
            ],
          ),
        ),
        Expanded(child: content),
      ],
    );
  }

  (LyricsScript, bool, List<String>?)? _view;

  /// Long-press (or right-click) on a line: share it, fix when it starts,
  /// add a break after it, or fix how its romaji reads. On a break: move
  /// it or take it away.
  void _lineActions(int index) {
    final line = _lines[index];
    final isBreak = line.text.isEmpty;
    final next = index + 1 < _lines.length ? _lines[index + 1] : null;
    final path = widget.songPath;

    void share() {
      final song = ref.read(currentSongProvider).value;
      if (song == null) return;
      showLyricShareSheet(
        context,
        song: song,
        lines: [for (final l in _lines) l.text],
        start: index,
      );
    }

    ListTile action(
      IconData icon,
      String title,
      VoidCallback onTap, {
      String? subtitle,
      required BuildContext sheet,
    }) => ListTile(
      leading: Icon(icon),
      title: Text(title),
      subtitle: subtitle == null ? null : Text(subtitle),
      onTap: () {
        Navigator.of(sheet).pop();
        onTap();
      },
    );

    showGlassSheet<void>(
      context: context,
      builder: (sheet) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!isBreak)
            action(
              Icons.ios_share_rounded,
              'Share as picture',
              share,
              sheet: sheet,
            ),
          action(
            Icons.timer_outlined,
            isBreak ? 'Move break' : 'Fix timing',
            () => _fixTiming(index),
            subtitle: isBreak ? null : 'When this line starts',
            sheet: sheet,
          ),
          if (!isBreak && !(next?.text.isEmpty ?? false))
            action(
              Icons.more_horiz_rounded,
              'Add break after this line',
              () => _addBreak(index),
              subtitle: 'Dots while the music plays on its own',
              sheet: sheet,
            ),
          if (isBreak)
            action(
              Icons.delete_outline_rounded,
              'Remove break',
              () => _saveTimes(
                removeLrcBreak(widget.lyrics.text, line.time),
                'Break removed',
              ),
              sheet: sheet,
            ),
          if (!isBreak && _foreign && path != null)
            action(
              Icons.spellcheck_rounded,
              'Fix romaji',
              () => showGlassSheet<void>(
                context: context,
                builder: (_) => _RomajiFixSheet(
                  songPath: path,
                  line: _texts[index],
                  romaji: _roman?[index],
                ),
              ),
              subtitle: 'When the song reads a word differently',
              sheet: sheet,
            ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  /// Between the lines around [index]: a break can't pass either.
  (Duration, Duration?) _between(int index) {
    const step = Duration(milliseconds: 10);
    final song = ref.read(currentSongProvider).value;
    return (
      index > 0 ? _lines[index - 1].time + step : Duration.zero,
      index + 1 < _lines.length
          ? _lines[index + 1].time - step
          : song?.duration,
    );
  }

  void _fixTiming(int index) {
    final line = _lines[index];
    final isBreak = line.text.isEmpty;
    final (earliest, latest) = isBreak
        ? _between(index)
        : (Duration.zero, null);
    showGlassSheet<void>(
      context: context,
      builder: (_) => _TimingSheet(
        title: isBreak ? 'Move break' : 'Fix timing',
        line: line.text,
        initial: line.time,
        earliest: earliest,
        latest: latest,
        offerAfter: !isBreak && index + 1 < _lines.length,
        onSave: (time, after) {
          if (time == line.time) return;
          _saveTimes(
            retimeLrc(widget.lyrics.text, line.time, time, after: after),
            isBreak ? 'Break moved' : 'Timing saved',
          );
        },
      ),
    );
  }

  /// A break after line [index]: before the next line starts. Starts at
  /// where the song is, when that's between them, else halfway.
  void _addBreak(int index) {
    const step = Duration(milliseconds: 10);
    final start = _lines[index].time + step;
    final end = index + 1 < _lines.length
        ? _lines[index + 1].time - step
        : ref.read(currentSongProvider).value?.duration;
    final now = ref.read(positionProvider).value ?? Duration.zero;
    final initial = now > start && (end == null || now < end)
        ? now
        : end == null
        ? start + const Duration(seconds: 5)
        : start + (end - start) ~/ 2;
    showGlassSheet<void>(
      context: context,
      builder: (_) => _TimingSheet(
        title: 'Add break',
        line: _lines[index].text,
        initial: initial,
        earliest: start,
        latest: end,
        onSave: (time, _) =>
            _saveTimes(addLrcBreak(widget.lyrics.text, time), 'Break added'),
      ),
    );
  }

  /// Saves [text] as the song's lyrics where they are kept, with Undo.
  Future<void> _saveTimes(String text, String done) async {
    final song = ref.read(currentSongProvider).value;
    if (song == null || song.path != widget.songPath) return;
    final messenger = ScaffoldMessenger.of(context);
    final editor = ref.read(songEditorProvider);
    final old = widget.lyrics;
    try {
      final saved = await editor.saveLyrics(song, text, lrcPath: old.lrcPath);
      showToast(
        messenger,
        done,
        actionLabel: 'Undo',
        onAction: () => editor
            .saveLyrics(saved, old.text, lrcPath: old.lrcPath)
            .catchError((Object error) {
              showToast(messenger, _saveFailed(error));
              return saved;
            }),
      );
    } catch (error) {
      showToast(messenger, _saveFailed(error));
    }
  }

  Widget _plain(BuildContext context, LyricsScript script) {
    final style = Theme.of(context).textTheme.titleMedium
        ?.copyWith(height: 1.6);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(0, 16, 0, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < _texts.length; i++)
            if (_shown(i, script) case (final text, final sub)) ...[
              Text(text, style: style),
              if (sub != null)
                Text(
                  sub,
                  style: style?.copyWith(
                    fontSize: (style.fontSize ?? 16) * 0.85,
                    color: context.colors.onSurfaceVariant,
                  ),
                ),
            ],
        ],
      ),
    );
  }

  Widget _synced(LyricsScript script) {
    // Rebuilt only when the sung line changes, not with every tick of the
    // position: every line, blurred, was being redrawn several times a
    // second, which kept a laptop's graphics chip busy.
    final lines = _lines;
    final current = ref.watch(
      positionProvider.select(
        (position) => currentLyricIndex(lines, position.value ?? Duration.zero),
      ),
    );
    if (current != _current) {
      _current = current;
      WidgetsBinding.instance.addPostFrameCallback((_) => _follow(current));
    }
    final noBlur = ref.watch(reduceBlurProvider);
    final style = TextStyle(
      fontSize: widget.compact ? 21 : 28,
      fontWeight: FontWeight.w800,
      height: 1.22,
      letterSpacing: -0.3,
      color: context.colors.onSurface,
    );

    return LayoutBuilder(
      builder: (context, box) => RepaintBoundary(
        child: NotificationListener<ScrollNotification>(
          onNotification: _onScroll,
          // Lines fade out at the top and bottom edges instead of being cut.
          child: ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (rect) => const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.transparent,
                Colors.black,
                Colors.black,
                Colors.transparent,
              ],
              stops: [0, 0.06, 0.82, 1],
            ).createShader(rect),
            // No scrollbar: the lines move along with the song, and a bar
            // beside them only looks like a stray line.
            child: ScrollConfiguration(
              behavior: ScrollConfiguration.of(context)
                  .copyWith(scrollbars: false),
              child: SingleChildScrollView(
                controller: _scroll,
                // Some room below: the last lines stop mid-panel with Up next
                // under them, instead of rising over half a panel of nothing.
                padding: EdgeInsets.only(top: 16, bottom: box.maxHeight * 0.3),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (index, line) in _lines.indexed)
                      KeyedSubtree(
                        key: _keys[index],
                        child: _Line(
                          line: line,
                          shown: _shown(index, script),
                          translation: _showTranslation
                              ? line.translation
                              : null,
                          // Distance from the sung line; while browsing all
                          // lines sit just behind it, readable and sharp.
                          distance: _browsing
                              ? (index == current ? 0 : 0.6)
                              : (index - current).abs().toDouble(),
                          blur: !_browsing && !noBlur,
                          style: style,
                          gap: line.text.isEmpty && index == current
                              ? _gap(index)
                              : null,
                          onTap: () =>
                              ref.read(audioHandlerProvider).seek(line.time),
                          // Long-press (right-click on the laptop): share,
                          // fix the timing, add or remove a break.
                          onLongPress: () => _lineActions(index),
                        ),
                      ),
                    // After the last line, what plays next, instead of
                    // empty space as the song ends.
                    const Padding(
                      padding: EdgeInsets.fromLTRB(8, 32, 8, 0),
                      child: _UpNext(),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// When the instrumental break (an empty line) at [index] starts and
  /// ends.
  (Duration, Duration) _gap(int index) {
    final start = _lines[index].time;
    final end = index + 1 < _lines.length
        ? _lines[index + 1].time
        : start + const Duration(seconds: 5);
    return (start, end);
  }
}

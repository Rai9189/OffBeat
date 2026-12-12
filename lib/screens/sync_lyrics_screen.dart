import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme.dart';
import '../core/utils/lrc_parser.dart';
import '../models/song.dart';
import '../providers/lyrics_script_provider.dart';
import '../providers/player_provider.dart';
import '../providers/power_provider.dart';
import '../services/romanizer.dart';
import '../widgets/seek_bar.dart';
import '../widgets/song_page.dart';

/// Times lyrics by hand: the song plays, and a tap on TAP marks when the
/// next line starts. Returns the lyrics as LRC, or null when left.
class SyncLyricsScreen extends ConsumerStatefulWidget {
  const SyncLyricsScreen({
    super.key,
    required this.song,
    required this.text,
    this.alternating = false,
  });

  final Song song;

  /// The lyrics as they are now, plain or already synced.
  final String text;

  /// Plain lyrics alternate with their translation, to start paired.
  final bool alternating;

  static Route<String> route(
    Song song,
    String text, {
    bool alternating = false,
  }) => MaterialPageRoute(
    builder: (_) =>
        SyncLyricsScreen(song: song, text: text, alternating: alternating),
  );

  @override
  ConsumerState<SyncLyricsScreen> createState() => _SyncLyricsScreenState();
}

/// One line to time, and its translation when it has one.
typedef _Unit = ({String text, String? translation});

class _SyncLyricsScreenState extends ConsumerState<SyncLyricsScreen> {
  /// Lyrics already synced keep their translations; plain ones are read
  /// line by line, or as pairs when every second line is a translation.
  late final List<LyricLine> _synced = parseLrc(widget.text);
  late final List<String> _plain = [
    for (final line in stripLrc(widget.text))
      if (line.isNotEmpty) line,
  ];
  late bool _pairs = widget.alternating;

  List<_Unit> get _units => _synced.isNotEmpty
      ? [
          for (final line in _synced)
            if (line.text.isNotEmpty)
              (text: line.text, translation: line.translation),
        ]
      : _pairs
      ? [
          for (var i = 0; i < _plain.length; i += 2)
            (
              text: _plain[i],
              translation: i + 1 < _plain.length ? _plain[i + 1] : null,
            ),
        ]
      : [for (final line in _plain) (text: line, translation: null)];

  late List<Duration?> _stamps = List.filled(_units.length, null);

  /// The line the next tap times.
  int _next = 0;

  /// Lyrics in another script (kanji, hangul, ...) get their romaji under
  /// each line while timing: hard to sing along to what can't be read.
  /// Only shown here, never saved with the lyrics.
  bool _showRoman = true;

  /// The romaji of [_romanFor]'s lines, once worked out.
  List<String>? _roman;

  /// The lines and fixed readings [_roman] is (being) worked out for.
  (List<String>, Map<String, String>)? _romanFor;

  void _romanize(List<String> texts, Map<String, String> fixes) {
    final wanted = _romanFor;
    if (wanted != null &&
        identical(wanted.$2, fixes) &&
        _sameLines(wanted.$1, texts)) {
      return;
    }
    final key = (texts, fixes);
    _romanFor = key;
    _roman = null;
    if (!hasForeignScript(texts) || looksLikeRomaji(texts)) return;
    romanize(texts, fixes: fixes, store: ref.read(readingStoreProvider)).then((
      roman,
    ) {
      if (mounted && identical(_romanFor, key)) setState(() => _roman = roman);
    });
  }

  static bool _sameLines(List<String> a, List<String> b) =>
      a.length == b.length &&
      Iterable.generate(a.length).every((i) => a[i] == b[i]);

  /// Each row's height: taller when romaji and a translation both show.
  double _rowHeight(List<_Unit> units) {
    final roman = _showRoman && _roman != null;
    final translated = units.any((u) => u.translation != null);
    return roman && translated ? 76 : 56;
  }

  final _scroll = ScrollController();

  // ponytail: a fixed allowance for how late a tap comes after hearing the
  // line; make it a setting if people's timing differs a lot.
  static const _reaction = Duration(milliseconds: 150);

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
    // Plays the song being timed, from the start, unless it's already on.
    final handler = ref.read(audioHandlerProvider);
    if (handler.currentSong?.path != widget.song.path) {
      handler.playQueue([widget.song], 0);
    } else {
      handler.seek(Duration.zero);
      handler.play();
    }
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    _scroll.dispose();
    super.dispose();
  }

  void _restart({bool pairs = false}) {
    setState(() {
      _pairs = pairs;
      _stamps = List.filled(_units.length, null);
      _next = 0;
    });
    ref.read(audioHandlerProvider).seek(Duration.zero);
  }

  void _tap() {
    if (_next >= _stamps.length) return;
    HapticFeedback.lightImpact();
    final position = ref.read(audioHandlerProvider).position - _reaction;
    setState(() {
      _stamps[_next] = position < Duration.zero ? Duration.zero : position;
      _next++;
    });
    _follow();
  }

  /// Takes back the last tap and goes back to just before that line, to
  /// try it again.
  void _undo() {
    if (_next == 0) return;
    final handler = ref.read(audioHandlerProvider);
    setState(() {
      _next--;
      _stamps[_next] = null;
    });
    final previous = _next == 0 ? null : _stamps[_next - 1];
    handler.seek(previous ?? Duration.zero);
    _follow();
  }

  /// Keeps the next line in the upper part of the list.
  void _follow() {
    if (!_scroll.hasClients) return;
    final rowHeight = _rowHeight(_units);
    _scroll.animateTo(
      (_next * rowHeight - 120).clamp(0, _scroll.position.maxScrollExtent),
      duration: context.motion(const Duration(milliseconds: 250)),
      curve: Curves.easeOutCubic,
    );
  }

  /// Enter taps, Backspace undoes: timing by key is steadier than aiming
  /// the mouse. Space stays play / pause, as everywhere else; other keys
  /// (K, ← →) keep their usual job too. Read before any focused button or
  /// the app's own shortcuts, so Enter never presses the last-clicked one.
  bool _onKey(KeyEvent event) {
    if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? false)) {
      return false;
    }
    final key = event.logicalKey;
    final ours =
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter ||
        key == LogicalKeyboardKey.backspace;
    if (!ours) return false;
    // Releases and held keys are swallowed too, but only a press counts.
    if (event is KeyDownEvent) {
      key == LogicalKeyboardKey.backspace ? _undo() : _tap();
    }
    return true;
  }

  String _lrc() {
    final units = _units;
    return [
      for (var i = 0; i < units.length; i++) ...[
        '${lrcTime(_stamps[i]!)}${units[i].text}',
        if (units[i].translation case final translation?)
          '${lrcTime(_stamps[i]!)}$translation',
      ],
    ].join('\n');
  }

  // Tapping along needs the screen: it stays on while the song plays.
  @override
  Widget build(BuildContext context) => KeepScreenOn(child: _page(context));

  Widget _page(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final units = _units;
    _romanize([
      for (final u in units) u.text,
    ], ref.watch(romajiFixesProvider(widget.song.path)));
    final roman = _showRoman ? _roman : null;
    final rowHeight = _rowHeight(units);
    final done = _next == units.length && units.isNotEmpty;
    final playing = ref.watch(playerStateProvider).value?.playing ?? false;
    final position = ref.watch(positionProvider).value ?? Duration.zero;
    final duration =
        ref.watch(durationProvider).value ??
        widget.song.duration ??
        Duration.zero;
    final handler = ref.read(audioHandlerProvider);

    return SongPage(
      title: 'Sync lyrics',
      song: widget.song,
      actions: [
        Padding(
          padding: const EdgeInsets.only(right: 8),
          child: FilledButton(
            onPressed: done ? () => Navigator.of(context).pop(_lrc()) : null,
            child: const Text('Done'),
          ),
        ),
      ],
      body: units.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text(
                  'Add the lyrics first, then time them here.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: colors.onSurfaceVariant),
                ),
              ),
            )
          // One readable column in the middle of a laptop window.
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: Column(
                  children: [
                    if (_synced.isEmpty && _plain.length > 1)
                      SwitchListTile(
                        title: const Text(
                          'Lines alternate with their translation',
                        ),
                        subtitle: const Text(
                          'Original, translation, original, ... '
                          'Each pair is timed with one tap',
                        ),
                        value: _pairs,
                        onChanged: (pairs) => _restart(pairs: pairs),
                      ),
                    if (_roman != null)
                      SwitchListTile(
                        title: const Text('Romaji'),
                        subtitle: const Text(
                          'Under each line, to read along. Not saved',
                        ),
                        value: _showRoman,
                        onChanged: (on) => setState(() => _showRoman = on),
                      ),
                    Expanded(
                      child: ListView.builder(
                        controller: _scroll,
                        itemExtent: rowHeight,
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        itemCount: units.length,
                        itemBuilder: (context, i) {
                          final stamp = _stamps[i];
                          final isNext = i == _next;
                          return ListTile(
                            selected: isNext,
                            selectedColor: colors.primary,
                            selectedTileColor: colors.primary.withValues(
                              alpha: 0.1,
                            ),
                            leading: SizedBox(
                              width: 56,
                              child: Text(
                                stamp == null
                                    ? (isNext ? 'next' : '')
                                    : lrcTime(stamp).substring(1, 9),
                                style: textTheme.labelMedium?.copyWith(
                                  color: isNext
                                      ? colors.primary
                                      : colors.onSurfaceVariant,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                            title: Text(
                              units[i].text,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              // The line to time stands out, bigger.
                              style:
                                  (isNext
                                          ? textTheme.titleMedium
                                          : textTheme.bodyLarge)
                                      ?.copyWith(
                                        fontWeight: isNext
                                            ? FontWeight.w700
                                            : null,
                                        color: stamp == null && !isNext
                                            ? colors.onSurfaceVariant
                                            : null,
                                      ),
                            ),
                            subtitle: _Under.of(
                              units[i],
                              roman?.elementAtOrNull(i),
                            ),
                          );
                        },
                      ),
                    ),
                    SafeArea(
                      top: false,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                        child: Column(
                          children: [
                            SeekBar(
                              position: position,
                              duration: duration,
                              onSeek: handler.seek,
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                IconButton(
                                  tooltip: 'Undo last tap',
                                  icon: const Icon(Icons.undo_rounded),
                                  onPressed: _next == 0 ? null : _undo,
                                ),
                                IconButton(
                                  tooltip: 'Start over',
                                  icon: const Icon(Icons.restart_alt_rounded),
                                  onPressed: () => _restart(pairs: _pairs),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: FilledButton(
                                    style: FilledButton.styleFrom(
                                      minimumSize: const Size.fromHeight(56),
                                      textStyle: textTheme.titleMedium
                                          ?.copyWith(
                                            fontWeight: FontWeight.w800,
                                          ),
                                    ),
                                    onPressed: done ? null : _tap,
                                    child: Text(
                                      done
                                          ? 'All timed'
                                          : Platform.isAndroid
                                          ? 'TAP'
                                          : 'TAP  ·  Enter',
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                IconButton.filledTonal(
                                  tooltip: playing ? 'Pause' : 'Play',
                                  iconSize: 28,
                                  icon: Icon(
                                    playing
                                        ? Icons.pause_rounded
                                        : Icons.play_arrow_rounded,
                                  ),
                                  onPressed: playing
                                      ? handler.pause
                                      : handler.play,
                                ),
                              ],
                            ),
                            Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Text(
                                Platform.isAndroid
                                    ? 'Tap TAP the moment each line starts.'
                                    : 'Enter: tap  ·  Backspace: undo  ·  '
                                          'Space: play / pause  ·  ← →: 5 s',
                                textAlign: TextAlign.center,
                                style: textTheme.bodySmall?.copyWith(
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}

/// The romaji worth showing under [line]: none when it reads the same,
/// as a line already in Latin letters does.
@visibleForTesting
String? romajiToShow(String line, String? roman) =>
    roman == null || roman.trim().isEmpty || roman.trim() == line.trim()
    ? null
    : roman;

/// What shows under a line: its romaji, faint, then its translation.
class _Under extends StatelessWidget {
  const _Under({this.roman, this.translation});

  final String? roman;
  final String? translation;

  /// Null when there's nothing to show: a line already in Latin letters
  /// reads the same in romaji.
  static Widget? of(_Unit unit, String? roman) {
    final shown = romajiToShow(unit.text, roman);
    if (shown == null && unit.translation == null) return null;
    return _Under(roman: shown, translation: unit.translation);
  }

  @override
  Widget build(BuildContext context) {
    final quiet = context.colors.onSurfaceVariant;
    Text line(String text, Color color) => Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(color: color),
    );
    final roman = this.roman;
    final translation = this.translation;
    if (roman == null) return line(translation ?? '', quiet);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        line(roman, quiet.withValues(alpha: 0.75)),
        if (translation != null) line(translation, quiet),
      ],
    );
  }
}

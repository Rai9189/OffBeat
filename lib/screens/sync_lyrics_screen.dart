import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/layout.dart';
import '../core/theme.dart';
import '../core/utils/lrc_parser.dart';
import '../models/song.dart';
import '../providers/lyrics_script_provider.dart';
import '../providers/player_provider.dart';
import '../providers/power_provider.dart';
import '../services/audio_handler.dart';
import '../services/romanizer.dart';
import '../widgets/dialogs.dart';
import '../widgets/glass.dart';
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

  /// Instrumental breaks, by the line they come before (the count of lines
  /// timed when Break was tapped; the line count for one at the end): the
  /// lyrics show dots there instead of keeping the last line lit.
  Map<int, Duration> _breaks = {};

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

  /// Each row's height: taller when romaji and a translation both show,
  /// and with the phone's text size, so a third line isn't cut off.
  double _rowHeight(List<_Unit> units) {
    final roman = _showRoman && _roman != null;
    final translated = units.any((u) => u.translation != null);
    return syncRowHeight(
      lines: roman && translated ? 3 : 2,
      textScaler: MediaQuery.textScalerOf(context),
    );
  }

  final _scroll = ScrollController();

  // ponytail: a fixed allowance for how late a tap comes after hearing the
  // line; make it a setting if people's timing differs a lot.
  static const _reaction = Duration(milliseconds: 150);

  late final OffBeatAudioHandler _handler = ref.read(audioHandlerProvider);

  /// The queue from before timing, when timing replaced it with this song:
  /// put back on leaving, so a long queue isn't lost to one song's lyrics.
  QueueSnapshot? _savedQueue;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
    _handler.timingLyrics = true;
    // Plays the song being timed, from the start, unless it's already on.
    if (_handler.currentSong?.path != widget.song.path) {
      _savedQueue = _handler.snapshotQueue();
      _handler.playQueue([widget.song], 0);
    } else {
      _handler.seek(Duration.zero);
      _handler.play();
    }
  }

  @override
  void dispose() {
    _handler.timingLyrics = false;
    // Not if other songs were chosen meanwhile: those stay.
    final saved = _savedQueue;
    if (saved != null && onlySong(_handler.songs, widget.song.path)) {
      _handler.restoreQueue(saved);
    }
    HardwareKeyboard.instance.removeHandler(_onKey);
    _scroll.dispose();
    super.dispose();
  }

  void _restart({bool pairs = false}) {
    setState(() {
      _pairs = pairs;
      _stamps = List.filled(_units.length, null);
      _breaks = {};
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

  /// The singing stops here: a break until the next line, once at most
  /// between two lines.
  bool get _canBreak => _next > 0 && !_breaks.containsKey(_next);

  void _break() {
    if (!_canBreak) return;
    HapticFeedback.lightImpact();
    final position = ref.read(audioHandlerProvider).position - _reaction;
    // Never before the line it follows.
    final after = _stamps[_next - 1]! + const Duration(milliseconds: 10);
    setState(() => _breaks[_next] = position < after ? after : position);
  }

  /// Takes back the last tap (or Break) and goes back to just before that
  /// line, to try it again.
  void _undo() {
    if (_next == 0) return;
    final handler = ref.read(audioHandlerProvider);
    if (_breaks.remove(_next) != null) {
      setState(() {});
      handler.seek(_stamps[_next - 1]!);
      return;
    }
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
        key == LogicalKeyboardKey.backspace ||
        key == LogicalKeyboardKey.keyB;
    if (!ours) return false;
    // Releases and held keys are swallowed too, but only a press counts.
    if (event is KeyDownEvent) {
      if (key == LogicalKeyboardKey.backspace) {
        _undo();
      } else if (key == LogicalKeyboardKey.keyB) {
        _break();
      } else {
        _tap();
      }
    }
    return true;
  }

  String _lrc() {
    final units = _units;
    return [
      for (var i = 0; i < units.length; i++) ...[
        if (_breaks[i] case final at?) lrcTime(at),
        '${lrcTime(_stamps[i]!)}${units[i].text}',
        if (units[i].translation case final translation?)
          '${lrcTime(_stamps[i]!)}$translation',
      ],
      if (_breaks[units.length] case final at?) lrcTime(at),
    ].join('\n');
  }

  // Tapping along needs the screen: it stays on while the song plays.
  @override
  Widget build(BuildContext context) => PopScope(
    // Taps made and not yet kept with Done: Back asks first, so a stray
    // swipe doesn't lose the timing of a whole song.
    canPop: _next == 0 || _finished,
    onPopInvokedWithResult: (didPop, _) async {
      if (didPop) return;
      if (await showConfirmDialog(
        context,
        title: 'Discard the timing?',
        message: '$_next of ${_stamps.length} lines are timed.',
        confirmLabel: 'Discard',
      )) {
        _leave();
      }
    },
    child: KeepScreenOn(child: _page(context)),
  );

  /// Set by Done (or Discard), so leaving doesn't ask again.
  bool _finished = false;

  /// Leaves with [lrc] (null: nothing kept), once the page no longer asks.
  void _leave([String? lrc]) {
    if (!mounted) return;
    setState(() => _finished = true);
    final navigator = Navigator.of(context);
    WidgetsBinding.instance.addPostFrameCallback((_) => navigator.pop(lrc));
  }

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

    final list = ListView.builder(
      controller: _scroll,
      itemExtent: rowHeight,
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: units.length,
      itemBuilder: (context, i) {
        final stamp = _stamps[i];
        final isNext = i == _next;
        final tile = ListTile(
          selected: isNext,
          selectedColor: colors.primary,
          leading: SizedBox(
            width: 56,
            child: isNext
                ? const Align(
                    alignment: Alignment.centerLeft,
                    child: _NextLabel(),
                  )
                : Text(
                    stamp == null ? '' : lrcTime(stamp).substring(1, 9),
                    style: textTheme.labelMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
          ),
          title: Text(
            units[i].text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            // The line to time stands out, bigger.
            style: (isNext ? textTheme.titleMedium : textTheme.bodyLarge)
                ?.copyWith(
                  fontWeight: isNext ? FontWeight.w700 : null,
                  color: stamp == null && !isNext
                      ? colors.onSurfaceVariant
                      : null,
                ),
          ),
          subtitle: _Under.of(units[i], roman?.elementAtOrNull(i)),
          // A break after this line: where the dots start.
          trailing: switch (_breaks[i + 1]) {
            final at? => Text(
              '• • •  ${lrcTime(at).substring(1, 9)}',
              style: textTheme.labelMedium?.copyWith(
                color: colors.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            null => null,
          },
        );
        if (!isNext) return tile;
        // Solid, so it still stands out on a photo
        // background, with a bar on its left.
        return DecoratedBox(
          decoration: BoxDecoration(
            color: colors.surface.withValues(alpha: 0.85),
            border: Border(left: BorderSide(color: colors.primary, width: 4)),
          ),
          child: tile,
        );
      },
    );

    final wide = context.isWideLayout;
    final hasOptions = _options(null).isNotEmpty;
    final progress = Text(
      done
          ? 'All ${units.length} lines timed'
          : '$_next of ${units.length} timed',
      style: textTheme.labelLarge?.copyWith(color: colors.onSurfaceVariant),
    );
    final tap = FilledButton(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(56),
        textStyle: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
      ),
      onPressed: done ? null : _tap,
      child: Text(
        done
            ? 'All timed'
            : Platform.isAndroid
            ? 'TAP'
            : 'TAP  ·  Enter',
      ),
    );
    final buttons = Row(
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
        // With its name: the dots alone didn't say what they do.
        Tooltip(
          message: Platform.isAndroid
              ? 'The singing stops here'
              : 'The singing stops here (B)',
          child: TextButton.icon(
            icon: const Icon(Icons.more_horiz_rounded),
            label: const Text('Break'),
            onPressed: _canBreak ? _break : null,
          ),
        ),
        const SizedBox(width: 8),
        // On the laptop TAP gets a row of its own in the panel.
        if (wide) const Spacer() else Expanded(child: tap),
        const SizedBox(width: 8),
        IconButton.filledTonal(
          tooltip: playing ? 'Pause' : 'Play',
          iconSize: 28,
          icon: Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
          onPressed: playing ? handler.pause : handler.play,
        ),
      ],
    );
    final help = Text(
      Platform.isAndroid
          ? 'Tap TAP the moment each line starts, Break when the singing '
                'stops for a while.'
          : wide
          ? 'Enter: tap\nB: break (singing stops)\nBackspace: undo\n'
                'Space: play / pause\n← →: 5 s'
          : 'Enter: tap  ·  B: break  ·  Backspace: undo  ·  '
                'Space: play / pause  ·  ← →: 5 s',
      textAlign: wide ? TextAlign.start : TextAlign.center,
      style: textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
    );
    final seek = SeekBar(
      position: position,
      duration: duration,
      onSeek: handler.seek,
    );

    return SongPage(
      title: 'Sync lyrics',
      song: widget.song,
      actions: [
        // The phone keeps the options in a sheet, so the lines get the room.
        if (!wide && hasOptions)
          IconButton(
            tooltip: 'Options',
            icon: const Icon(Icons.tune_rounded),
            onPressed: _openOptions,
          ),
        Padding(
          padding: const EdgeInsets.only(right: 8),
          child: FilledButton(
            onPressed: done ? () => _leave(_lrc()) : null,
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
          : wide
          // Laptop: the lines down the left, everything else in a panel on
          // the right.
          ? Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1200),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 16,
                    children: [
                      Expanded(child: list),
                      SizedBox(
                        width: 340,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: colors.surfaceContainer,
                            borderRadius: BorderRadius.circular(Radii.medium),
                          ),
                          child: ListView(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            children: [
                              ..._options(null),
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  12,
                                  16,
                                  0,
                                ),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  spacing: 12,
                                  children: [
                                    progress,
                                    seek,
                                    buttons,
                                    tap,
                                    help,
                                  ],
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
            )
          // Phone: the lines, then the controls under the thumb.
          : Column(
              children: [
                Expanded(child: list),
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                    child: Column(
                      children: [
                        seek,
                        const SizedBox(height: 8),
                        buttons,
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            spacing: 8,
                            children: [
                              progress,
                              Flexible(child: help),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  /// The switches for how the lines are read; [refresh] redraws the sheet
  /// they're in on the phone.
  List<Widget> _options(VoidCallback? refresh) => [
    if (_synced.isEmpty && _plain.length > 1)
      SwitchListTile(
        title: const Text('Lines alternate with their translation'),
        subtitle: const Text(
          'Original, translation, original, ... Each pair is timed with '
          'one tap',
        ),
        value: _pairs,
        onChanged: (pairs) {
          _restart(pairs: pairs);
          refresh?.call();
        },
      ),
    if (_roman != null)
      SwitchListTile(
        title: const Text('Romaji'),
        subtitle: const Text('Under each line, to read along. Not saved'),
        value: _showRoman,
        onChanged: (on) {
          setState(() => _showRoman = on);
          refresh?.call();
        },
      ),
  ];

  void _openOptions() => showGlassSheet<void>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setSheet) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ..._options(() => setSheet(() {})),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
}

/// The height of a row of [lines] lines of text: 56 for two and 76 for
/// three at the normal text size, growing with [textScaler].
@visibleForTesting
double syncRowHeight({
  required int lines,
  TextScaler textScaler = TextScaler.noScaling,
}) {
  final text = lines >= 3 ? 60.0 : 40.0;
  return 16 + textScaler.scale(text);
}

/// The romaji worth showing under [line]: none when it reads the same,
/// as a line already in Latin letters does.
@visibleForTesting
String? romajiToShow(String line, String? roman) =>
    roman == null || roman.trim().isEmpty || roman.trim() == line.trim()
    ? null
    : roman;

/// "NEXT" on a solid chip: marks the line the next tap times.
class _NextLabel extends StatelessWidget {
  const _NextLabel();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.primary,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        child: Text(
          'NEXT',
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
            color: colors.onPrimary,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.5,
          ),
        ),
      ),
    );
  }
}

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

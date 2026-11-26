import 'dart:async';
import 'dart:math' as math;
import 'dart:math' show max, min;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme.dart';
import '../core/utils/lrc_parser.dart';
import '../providers/lyrics_script_provider.dart';
import '../providers/player_provider.dart';
import '../providers/theme_provider.dart';
import '../services/lyrics_loader.dart';
import '../services/romanizer.dart';
import 'glass.dart';
import 'lyric_share_sheet.dart';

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
  const LyricsView({super.key, required this.lyrics, this.songPath});

  final Lyrics lyrics;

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

  /// The words of each line (or of each row, for plain lyrics).
  late final List<String> _texts = _lines.isEmpty
      ? widget.lyrics.text.split('\n')
      : [for (final line in _lines) line.text];

  /// Written in a script that can be romanized (Japanese, Korean, ...).
  late final bool _foreign = hasForeignScript(_texts);

  /// Some lines carry a translation (a second line at the same time).
  late final bool _translated = _lines.any((l) => l.translation != null);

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
    romanize(_texts, fixes: fixes).then((roman) {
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
      WidgetsBinding.instance.addPostFrameCallback((_) => _follow(_current));
    }
    final content = _lines.isEmpty ? _plain(context, script) : _synced(script);
    if (!_foreign && !_translated) return content;
    // Original, romanized or both, and the translation: only offered for
    // lyrics that have them.
    // A row of its own above the lines, so it never covers one.
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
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
                      onTap: () =>
                          ref.read(lyricsScriptProvider.notifier).set(option),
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
                    onTap: () =>
                        setState(() => _showTranslation = !_showTranslation),
                  ),
                ],
              ),
          ],
        ),
        const SizedBox(height: 4),
        Expanded(child: content),
      ],
    );
  }

  (LyricsScript, bool, List<String>?)? _view;

  /// Long-press on a line: share it, or fix how its romaji reads.
  void _lineActions(int index) {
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

    final path = widget.songPath;
    if (!_foreign || path == null) return share();
    showGlassSheet<void>(
      context: context,
      builder: (sheet) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.ios_share_rounded),
            title: const Text('Share as picture'),
            onTap: () {
              Navigator.of(sheet).pop();
              share();
            },
          ),
          ListTile(
            leading: const Icon(Icons.spellcheck_rounded),
            title: const Text('Fix romaji'),
            subtitle: const Text('When the song reads a word differently'),
            onTap: () {
              Navigator.of(sheet).pop();
              showGlassSheet<void>(
                context: context,
                builder: (_) => _RomajiFixSheet(
                  songPath: path,
                  line: _texts[index],
                  romaji: _roman?[index],
                ),
              );
            },
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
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
    final position = ref.watch(positionProvider).value ?? Duration.zero;
    final current = currentLyricIndex(_lines, position);
    if (current != _current) {
      _current = current;
      WidgetsBinding.instance.addPostFrameCallback((_) => _follow(current));
    }
    final noBlur = ref.watch(reduceBlurProvider);
    final style = TextStyle(
      fontSize: 28,
      fontWeight: FontWeight.w800,
      height: 1.22,
      letterSpacing: -0.3,
      color: context.colors.onSurface,
    );

    return LayoutBuilder(
      builder: (context, box) => NotificationListener<ScrollNotification>(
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
          child: SingleChildScrollView(
            controller: _scroll,
            // Room below, so the last line can still come up to the top.
            padding: EdgeInsets.only(top: 16, bottom: box.maxHeight * 0.7),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (index, line) in _lines.indexed)
                  KeyedSubtree(
                    key: _keys[index],
                    child: _Line(
                      line: line,
                      shown: _shown(index, script),
                      translation: _showTranslation ? line.translation : null,
                      // Distance from the sung line; while browsing all
                      // lines sit just behind it, readable and sharp.
                      distance: _browsing
                          ? (index == current ? 0 : 0.6)
                          : (index - current).abs().toDouble(),
                      blur: !_browsing && !noBlur,
                      style: style,
                      gapProgress: line.text.isEmpty && index == current
                          ? _gapProgress(index, position)
                          : null,
                      onTap: () =>
                          ref.read(audioHandlerProvider).seek(line.time),
                      // Long-press: share this line and the next as a picture.
                      onLongPress: line.text.isEmpty
                          ? null
                          : () => _lineActions(index),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// How far through an instrumental break (an empty line) the song is.
  double _gapProgress(int index, Duration position) {
    final start = _lines[index].time;
    final end = index + 1 < _lines.length
        ? _lines[index + 1].time
        : start + const Duration(seconds: 5);
    final length = (end - start).inMilliseconds;
    if (length <= 0) return 1;
    return ((position - start).inMilliseconds / length).clamp(0.0, 1.0);
  }
}

class _Line extends StatelessWidget {
  const _Line({
    required this.line,
    required this.shown,
    this.translation,
    required this.distance,
    required this.blur,
    required this.style,
    required this.gapProgress,
    required this.onTap,
    this.onLongPress,
  });

  final LyricLine line;

  /// The words to show and, under them, their romanization (or null).
  final (String, String?) shown;

  /// The line in another language, under the rest; null when hidden.
  final String? translation;
  final double distance;
  final bool blur;
  final TextStyle style;

  /// For the break being played: how far through it, to light the dots.
  final double? gapProgress;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  /// [values] read at a fractional [at], ending on the last entry.
  static double _at(List<double> values, double at) {
    final i = at.floor().clamp(0, values.length - 1);
    final next = math.min(i + 1, values.length - 1);
    final t = (at - i).clamp(0.0, 1.0);
    return values[i] + (values[next] - values[i]) * t;
  }

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(Radii.medium),
      onTap: onTap,
      onLongPress: onLongPress,
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: distance),
        duration: context.motion(const Duration(milliseconds: 450)),
        curve: Curves.easeOutCubic,
        builder: (context, d, _) {
          final alpha = _at(_falloffAlpha, d);
          final sigma = blur ? _at(_falloffBlur, d) : 0.0;
          final (text, sub) = shown;
          Widget content = line.text.isEmpty
              ? _GapDots(progress: gapProgress, color: style.color!)
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      text,
                      style: style.copyWith(
                        color: style.color!.withValues(alpha: alpha),
                      ),
                    ),
                    // The romanization, smaller, under the original.
                    if (sub != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          sub,
                          style: style.copyWith(
                            fontSize: 17,
                            fontWeight: FontWeight.w600,
                            height: 1.25,
                            color: style.color!.withValues(alpha: alpha * 0.7),
                          ),
                        ),
                      ),
                    // The translation, quieter still, so the sung words lead.
                    if (translation case final translation?)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          translation,
                          style: style.copyWith(
                            fontSize: 16,
                            fontWeight: FontWeight.w500,
                            height: 1.3,
                            color: style.color!.withValues(alpha: alpha * 0.6),
                          ),
                        ),
                      ),
                  ],
                );
          if (line.text.isEmpty) {
            content = Opacity(opacity: alpha, child: content);
          }
          // The sung line a touch larger than the rest.
          content = Transform.scale(
            scale: 1 - math.min(d, 1) * 0.02,
            alignment: Alignment.centerLeft,
            child: content,
          );
          if (sigma > 0.05) {
            content = ImageFiltered(
              imageFilter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
              child: content,
            );
          }
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
            child: content,
          );
        },
      ),
    );
  }
}

/// An instrumental break, counted out with three dots that light up as it
/// passes; unlit while it isn't the part playing.
class _GapDots extends StatelessWidget {
  const _GapDots({required this.progress, required this.color});

  final double? progress;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final progress = this.progress;
    return Row(
      children: [
        for (var i = 0; i < 3; i++)
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: AnimatedContainer(
              duration: context.motion(const Duration(milliseconds: 300)),
              width: 12,
              height: 12,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: color.withValues(
                  alpha: progress != null && progress > i / 3 ? 1 : 0.3,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// One choice in a [_Pill].
typedef _Segment = ({String label, String tooltip, VoidCallback onTap});

/// A pill of frosted glass, the song's colors showing through, with
/// [segments] side by side. A solid highlight, which reads on any cover,
/// slides to the [selected] one; with none selected it fades away.
class _Pill extends StatelessWidget {
  const _Pill({required this.segments, required this.selected});

  final List<_Segment> segments;
  final int? selected;

  static const _width = 52.0;
  static const _height = 36.0;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final motion = context.motion(const Duration(milliseconds: 250));
    final n = segments.length;
    final at = selected ?? 0;
    return Glass(
      color: colors.onSurface.withValues(alpha: 0.1),
      borderRadius: BorderRadius.circular(Radii.pill),
      child: SizedBox(
        width: _width * n,
        height: _height,
        child: Stack(
          children: [
            AnimatedAlign(
              alignment: Alignment(n == 1 ? 0 : -1 + 2 * at / (n - 1), 0),
              duration: motion,
              curve: Curves.easeOutCubic,
              child: AnimatedOpacity(
                opacity: selected == null ? 0 : 1,
                duration: motion,
                child: Container(
                  width: _width,
                  height: _height,
                  decoration: ShapeDecoration(
                    shape: const StadiumBorder(),
                    color: colors.onSurface,
                  ),
                ),
              ),
            ),
            Material(
              type: MaterialType.transparency,
              child: Row(
                children: [
                  for (final (i, segment) in segments.indexed)
                    Tooltip(
                      message: segment.tooltip,
                      child: InkWell(
                        // The touch ripple keeps to the pill's shape.
                        customBorder: const StadiumBorder(),
                        onTap: () {
                          HapticFeedback.selectionClick();
                          segment.onTap();
                        },
                        child: SizedBox(
                          width: _width,
                          height: _height,
                          child: Center(
                            child: AnimatedDefaultTextStyle(
                              duration: motion,
                              style: DefaultTextStyle.of(context).style
                                  .copyWith(
                                    fontWeight: FontWeight.w800,
                                    color: i == selected
                                        ? colors.surface
                                        : colors.onSurface,
                                  ),
                              child: Text(segment.label),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Picks the word of a line that the song sings differently and says how
/// it's sung, e.g. "ken" (剣) as "tsurugi". Words show as romaji first, so
/// no Japanese is needed: match them to what you hear. Without the
/// dictionary (Windows) the line's kanji are picked instead. The fix holds
/// for the whole song; fixes made before are listed to undo.
class _RomajiFixSheet extends ConsumerStatefulWidget {
  const _RomajiFixSheet({
    required this.songPath,
    required this.line,
    required this.romaji,
  });

  final String songPath;
  final String line;

  /// How the line reads now, when it's been worked out.
  final String? romaji;

  @override
  ConsumerState<_RomajiFixSheet> createState() => _RomajiFixSheetState();
}

class _RomajiFixSheetState extends ConsumerState<_RomajiFixSheet> {
  late final _chars = [
    for (final rune in widget.line.runes) String.fromCharCode(rune),
  ];
  final _picked = <int>{};
  final _reading = TextEditingController();

  /// The line's words with their romaji; null without the dictionary.
  late final _words = romajiWords(widget.line);
  int? _pickedWord;

  static final _latin = RegExp(r"^[a-zA-Z' -]+$");

  @override
  void dispose() {
    _reading.dispose();
    super.dispose();
  }

  /// The picked kanji as one word; null when they don't sit side by side.
  String? get _word {
    if (_picked.isEmpty) return null;
    final first = _picked.reduce(min);
    final last = _picked.reduce(max);
    if (last - first + 1 != _picked.length) return null;
    return _chars.sublist(first, last + 1).join();
  }

  Future<void> _save(String word) async {
    final navigator = Navigator.of(context);
    await ref
        .read(romajiFixesProvider(widget.songPath).notifier)
        .set(word, _reading.text.trim().toLowerCase());
    // Shows the fix: romaji were off.
    if (ref.read(lyricsScriptProvider) == LyricsScript.original) {
      await ref.read(lyricsScriptProvider.notifier).set(LyricsScript.both);
    }
    navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final fixes = ref.watch(romajiFixesProvider(widget.songPath));
    return FutureBuilder(
      future: _words,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Padding(
            padding: EdgeInsets.all(32),
            child: Center(child: CircularProgressIndicator()),
          );
        }
        final words = snapshot.data;
        return _sheet(context, fixes, words?.isEmpty ?? true ? null : words);
      },
    );
  }

  /// The sheet, picking from [words] or, when null, from the kanji.
  Widget _sheet(
    BuildContext context,
    Map<String, String> fixes,
    List<({String word, String romaji})>? words,
  ) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final kanji = [
      for (final (i, char) in _chars.indexed)
        if (isKanji(char)) i,
    ];
    final picked = words == null || _pickedWord == null
        ? null
        : words[_pickedWord!];
    final word = words == null ? _word : picked?.word;
    final heard = picked == null ? null : fixes[picked.word] ?? picked.romaji;
    bool ready() => word != null && _latin.hasMatch(_reading.text.trim());
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        16 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Fix romaji', style: textTheme.titleLarge),
          const SizedBox(height: 8),
          Text(widget.line, style: textTheme.titleMedium),
          if (widget.romaji case final romaji?)
            Text(romaji, style: TextStyle(color: colors.onSurfaceVariant)),
          const SizedBox(height: 16),
          if (words != null) ...[
            Text(
              'Tap the word that sounds different in the song',
              style: textTheme.labelLarge,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (i, w) in words.indexed)
                  FilterChip(
                    showCheckmark: false,
                    selected: _pickedWord == i,
                    onSelected: (on) =>
                        setState(() => _pickedWord = on ? i : null),
                    label: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // The romaji first: that's what's compared with
                        // what's heard. A fixed reading shows in the accent.
                        Text(
                          fixes[w.word] ?? w.romaji,
                          style: textTheme.titleMedium?.copyWith(
                            color: fixes.containsKey(w.word)
                                ? colors.primary
                                : null,
                          ),
                        ),
                        Text(
                          w.word,
                          style: textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            ListenableBuilder(
              listenable: _reading,
              builder: (context, _) => TextField(
                controller: _reading,
                autocorrect: false,
                enableSuggestions: false,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) {
                  if (ready()) _save(word!);
                },
                decoration: InputDecoration(
                  labelText: heard == null ? 'Sung as' : '"$heard" is sung as',
                  hintText: 'e.g. tsurugi',
                ),
              ),
            ),
          ] else if (kanji.isEmpty)
            Text(
              'This line has no kanji to fix.',
              style: TextStyle(color: colors.onSurfaceVariant),
            )
          else ...[
            Text(
              'Tap the kanji the song reads differently',
              style: textTheme.labelLarge,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final i in kanji)
                  FilterChip(
                    label: Text(_chars[i], style: textTheme.titleMedium),
                    showCheckmark: false,
                    selected: _picked.contains(i),
                    onSelected: (on) =>
                        setState(() => on ? _picked.add(i) : _picked.remove(i)),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            ListenableBuilder(
              listenable: _reading,
              builder: (context, _) => TextField(
                controller: _reading,
                autocorrect: false,
                enableSuggestions: false,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) {
                  if (ready()) _save(word!);
                },
                decoration: InputDecoration(
                  labelText: word == null ? 'Sung as' : '$word is sung as',
                  hintText: 'e.g. tsurugi',
                  errorText: _picked.isNotEmpty && word == null
                      ? 'Pick kanji that sit next to each other'
                      : null,
                ),
              ),
            ),
          ],
          if (fixes.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text('Fixed in this song', style: textTheme.labelLarge),
            for (final MapEntry(key: fixed, value: romaji) in fixes.entries)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text('$fixed → $romaji'),
                trailing: IconButton(
                  tooltip: 'Undo this fix',
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => ref
                      .read(romajiFixesProvider(widget.songPath).notifier)
                      .set(fixed, null),
                ),
              ),
          ],
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.centerRight,
            child: ListenableBuilder(
              listenable: _reading,
              builder: (context, _) {
                return FilledButton(
                  onPressed: ready() ? () => _save(word!) : null,
                  child: const Text('Save'),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

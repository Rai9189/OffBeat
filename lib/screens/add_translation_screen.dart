import 'dart:async';

import 'package:flutter/material.dart';

import '../core/layout.dart';
import '../core/theme.dart';
import '../core/utils/lrc_parser.dart';
import '../models/song.dart';
import '../widgets/song_page.dart';

/// Takes a translation pasted as one block and slots its lines in under
/// the lyrics, verse by verse. Returns the new lyrics, or null when left.
class AddTranslationScreen extends StatelessWidget {
  const AddTranslationScreen({super.key, required this.lyrics, this.song});

  final String lyrics;

  /// The song whose lyrics these are, named in the top bar on the laptop.
  final Song? song;

  static Route<String> route(String lyrics, {Song? song}) => MaterialPageRoute(
    builder: (_) => AddTranslationScreen(lyrics: lyrics, song: song),
  );

  @override
  Widget build(BuildContext context) => PairLinesPage(
    lyrics: lyrics,
    song: song,
    kind: PairKind.translation,
    onDone: (pasted) =>
        Navigator.of(context).pop(addTranslation(lyrics, pasted)),
  );
}

/// Takes romaji pasted as one block (e.g. from a lyrics site) and gives
/// each lyric line its own. Returns line → romaji, or null when left.
class AddRomajiScreen extends StatelessWidget {
  const AddRomajiScreen({super.key, required this.lyrics, this.song});

  final String lyrics;
  final Song? song;

  static Route<Map<String, String>> route(String lyrics, {Song? song}) =>
      MaterialPageRoute(
        builder: (_) => AddRomajiScreen(lyrics: lyrics, song: song),
      );

  @override
  Widget build(BuildContext context) => PairLinesPage(
    lyrics: lyrics,
    song: song,
    kind: PairKind.romaji,
    onDone: (pasted) => Navigator.of(context).pop(romajiByLine(lyrics, pasted)),
  );
}

/// Each lyric line → its romaji from [pasted], for lines that got one.
Map<String, String> romajiByLine(String lyrics, String pasted) => {
  for (final verse in pairLines(lyrics, pasted))
    for (final (:line, :paired) in verse)
      if (paired != null && paired.trim().isNotEmpty) line.trim(): paired,
};

/// How many lines of [lyrics] have their own romaji in [romaji].
int linesWithRomaji(String lyrics, Map<String, String> romaji) => [
  for (final verse in versesToTranslate(lyrics))
    for (final line in verse)
      if (romaji.containsKey(line.trim())) line,
].length;

/// What is pasted: the words differ, the page is the same.
enum PairKind {
  translation('Add translation', 'translation', 'Add'),
  romaji('Add romaji', 'romaji', 'Add');

  const PairKind(this.title, this.noun, this.button);

  final String title;
  final String noun;
  final String button;
}

/// Paste on one side, and see each lyric line with the line it gets on
/// the other, verse by verse, so what's off shows before anything changes.
class PairLinesPage extends StatefulWidget {
  const PairLinesPage({
    super.key,
    required this.lyrics,
    required this.kind,
    required this.onDone,
    this.song,
  });

  final String lyrics;
  final PairKind kind;
  final Song? song;

  /// Called with the pasted text once every verse lines up.
  final ValueChanged<String> onDone;

  @override
  State<PairLinesPage> createState() => _PairLinesPageState();
}

typedef _Fit = ({String label, int lines, int translated});

class _PairLinesPageState extends State<PairLinesPage> {
  final _pasted = TextEditingController();
  late final bool _synced = parseLrc(widget.lyrics).isNotEmpty;

  /// The text the preview was worked out for. A long paste is worked out
  /// once typing pauses, not at every key: each time went through all of
  /// it, seconds a key with thousands of lines.
  String _shown = '';
  Timer? _settle;

  @override
  void initState() {
    super.initState();
    _pasted.addListener(_changed);
  }

  /// Moving the cursor changes nothing to work out.
  void _changed() {
    final text = _pasted.text;
    if (text == _shown) return;
    _settle?.cancel();
    if (text.length < _longPaste) return setState(() => _shown = text);
    _settle = Timer(const Duration(milliseconds: 300), () {
      if (mounted) setState(() => _shown = _pasted.text);
    });
  }

  static const _longPaste = 4000;

  @override
  void dispose() {
    _settle?.cancel();
    _pasted.dispose();
    super.dispose();
  }

  /// The box keeps its own state: rebuilding the page doesn't rebuild it.
  late final Widget _field = TextField(
    controller: _pasted,
    expands: true,
    maxLines: null,
    textAlignVertical: TextAlignVertical.top,
    decoration: InputDecoration(
      hintText: 'Paste the ${widget.kind.noun}',
      helperText: _synced
          ? 'One line for each line of the lyrics, in order'
          : 'One line for each line of the lyrics, with a blank line '
                'between verses',
      helperMaxLines: 2,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final noun = widget.kind.noun;
    final text = _shown;
    return Builder(
      builder: (context) {
        final fit = translationFit(widget.lyrics, text);
        final pairs = pairLines(widget.lyrics, text);
        final empty = text.trim().isEmpty;
        final off = fit.where((v) => v.lines != v.translated).length;
        final summary = Text(
          empty
              ? 'Paste the $noun to see how it lines up'
              : off == 0
              ? 'Every line has its $noun'
              : off == 1
              ? "1 verse doesn't match. Join or split lines of the $noun "
                    'until it does.'
              : "$off verses don't match. Join or split lines of the "
                    '$noun until they do.',
          style: TextStyle(
            color: empty || off == 0 ? colors.onSurfaceVariant : colors.error,
          ),
        );
        final field = _field;
        final preview = _Preview(
          pairs: pairs,
          fit: fit,
          empty: empty,
          kind: widget.kind,
        );
        return SongPage(
          title: widget.kind.title,
          song: widget.song,
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: FilledButton(
                onPressed: empty || off > 0 || text != _pasted.text
                    ? null
                    : () => widget.onDone(text),
                child: Text(widget.kind.button),
              ),
            ),
          ],
          body: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: context.isWideLayout
                  // Laptop: paste on the left, the lines paired on the right.
                  ? Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 1200),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: 16,
                          children: [
                            Expanded(
                              flex: 2,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(child: field),
                                  const SizedBox(height: 8),
                                  summary,
                                ],
                              ),
                            ),
                            Expanded(flex: 3, child: preview),
                          ],
                        ),
                      ),
                    )
                  // Phone: the box on top, the lines paired below.
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(flex: 2, child: field),
                        const SizedBox(height: 12),
                        summary,
                        const SizedBox(height: 8),
                        Expanded(flex: 3, child: preview),
                      ],
                    ),
            ),
          ),
        );
      },
    );
  }
}

/// Each verse with how it fits, then its lines, each with the pasted line
/// it gets under it, or a dash where none is left.
class _Preview extends StatelessWidget {
  const _Preview({
    required this.pairs,
    required this.fit,
    required this.empty,
    required this.kind,
  });

  final List<List<({String line, String? paired})>> pairs;
  final List<_Fit> fit;
  final bool empty;
  final PairKind kind;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceContainer,
        borderRadius: BorderRadius.circular(Radii.medium),
      ),
      // Laid out as it scrolls into view: a long paste can make many.
      child: _lazyList(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
        children: [
          Text(
            'Preview',
            style: textTheme.titleSmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          for (var v = 0; v < fit.length; v++) ...[
            const SizedBox(height: 16),
            Row(
              spacing: 8,
              children: [
                Text(
                  v < pairs.length ? 'Verse ${v + 1}' : 'Extra',
                  style: textTheme.labelLarge,
                ),
                Flexible(
                  child: _VerseStatus(fit: fit[v], empty: empty, kind: kind),
                ),
              ],
            ),
            const SizedBox(height: 6),
            if (v < pairs.length)
              for (final (:line, :paired) in pairs[v])
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(line, style: textTheme.bodyLarge),
                      if (!empty)
                        Padding(
                          padding: const EdgeInsets.only(left: 12),
                          child: Text(
                            paired ?? '—',
                            style: textTheme.bodyMedium?.copyWith(
                              color: paired == null
                                  ? colors.error
                                  : colors.primary,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
          ],
        ],
      ),
    );
  }
}

Widget _lazyList({
  required EdgeInsetsGeometry padding,
  required List<Widget> children,
}) => ListView.builder(
  padding: padding,
  itemCount: children.length,
  itemBuilder: (context, i) => children[i],
);

/// How a verse's pasted lines fit, in words: "4 of 4 lines", or what's off.
class _VerseStatus extends StatelessWidget {
  const _VerseStatus({
    required this.fit,
    required this.empty,
    required this.kind,
  });

  final _Fit fit;
  final bool empty;
  final PairKind kind;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    String lines(int n) => '$n ${n == 1 ? 'line' : 'lines'}';
    final fits = fit.lines == fit.translated;
    final (text, color, icon) = empty
        ? (lines(fit.lines), colors.onSurfaceVariant, null)
        : fit.lines == 0
        ? (
            'Extra verse in the ${kind.noun}: ${lines(fit.translated)}',
            colors.error,
            Icons.warning_amber_rounded,
          )
        : fits
        ? (
            '${fit.translated} of ${lines(fit.lines)}',
            colors.primary,
            Icons.check_rounded,
          )
        : (
            '${lines(fit.lines)}, the ${kind.noun} has ${fit.translated}',
            colors.error,
            Icons.warning_amber_rounded,
          );
    return Row(
      spacing: 6,
      children: [
        if (icon != null) Icon(icon, size: 16, color: color),
        Flexible(
          child: Text(
            text,
            style: Theme.of(context).textTheme.labelMedium
                ?.copyWith(color: color),
          ),
        ),
      ],
    );
  }
}

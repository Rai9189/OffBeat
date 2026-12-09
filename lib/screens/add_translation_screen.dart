import 'package:flutter/material.dart';

import '../core/layout.dart';
import '../core/theme.dart';
import '../core/utils/lrc_parser.dart';
import '../models/song.dart';
import '../widgets/song_page.dart';

/// Takes a translation pasted as one block and slots its lines in under
/// the lyrics, verse by verse. Shows which verses don't line up before
/// anything changes. Returns the new lyrics, or null when left.
///
/// On the laptop the lyrics and the translation sit side by side, so each
/// verse can be checked against its translation without scrolling.
class AddTranslationScreen extends StatefulWidget {
  const AddTranslationScreen({super.key, required this.lyrics, this.song});

  final String lyrics;

  /// The song whose lyrics these are, named in the top bar on the laptop.
  final Song? song;

  static Route<String> route(String lyrics, {Song? song}) => MaterialPageRoute(
    builder: (_) => AddTranslationScreen(lyrics: lyrics, song: song),
  );

  @override
  State<AddTranslationScreen> createState() => _AddTranslationScreenState();
}

typedef _Fit = ({String label, int lines, int translated});

class _AddTranslationScreenState extends State<AddTranslationScreen> {
  final _translation = TextEditingController();
  late final bool _synced = parseLrc(widget.lyrics).isNotEmpty;
  late final List<List<String>> _verses = versesToTranslate(widget.lyrics);

  @override
  void dispose() {
    _translation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return ListenableBuilder(
      listenable: _translation,
      builder: (context, _) {
        final fit = translationFit(widget.lyrics, _translation.text);
        final empty = _translation.text.trim().isEmpty;
        final off = fit.where((v) => v.lines != v.translated).length;
        final summary = Text(
          empty
              ? 'Paste the translation to see how it lines up'
              : off == 0
              ? 'Every line has its translation'
              : off == 1
              ? "1 verse doesn't match. Join or split lines of "
                    'the translation until it does.'
              : "$off verses don't match. Join or split lines of "
                    'the translation until they do.',
          style: TextStyle(
            color: empty || off == 0 ? colors.onSurfaceVariant : colors.error,
          ),
        );
        final field = TextField(
          controller: _translation,
          expands: true,
          maxLines: null,
          textAlignVertical: TextAlignVertical.top,
          decoration: InputDecoration(
            hintText: 'Paste the translation',
            helperText: _synced
                ? 'One line for each line of the lyrics, in order'
                : 'One line for each line of the lyrics, with a '
                      'blank line between verses',
            helperMaxLines: 2,
          ),
        );
        return SongPage(
          title: 'Add translation',
          song: widget.song,
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: FilledButton(
                onPressed: empty || off > 0
                    ? null
                    : () => Navigator.of(
                        context,
                      ).pop(addTranslation(widget.lyrics, _translation.text)),
                child: const Text('Add'),
              ),
            ),
          ],
          body: SafeArea(
            top: false,
            child: context.isWideLayout
                ? _sideBySide(fit, empty, summary, field)
                : _stacked(fit, empty, summary, field),
          ),
        );
      },
    );
  }

  /// Laptop: the lyrics verse by verse on the left, each with how its
  /// translation fits; the box to paste into on the right.
  Widget _sideBySide(List<_Fit> fit, bool empty, Widget summary, Widget field) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1200),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 16,
            children: [
              Expanded(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.surfaceContainer,
                    borderRadius: BorderRadius.circular(Radii.medium),
                  ),
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
                    children: [
                      Text(
                        'Lyrics',
                        style: textTheme.titleSmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 12),
                      for (var i = 0; i < fit.length; i++) ...[
                        if (i < _verses.length)
                          for (final line in _verses[i])
                            Padding(
                              padding: const EdgeInsets.only(bottom: 4),
                              child: Text(line, style: textTheme.bodyLarge),
                            ),
                        _VerseStatus(fit: fit[i], empty: empty),
                        const SizedBox(height: 16),
                      ],
                    ],
                  ),
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: field),
                    const SizedBox(height: 8),
                    summary,
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Phone: the box on top, then each verse's first line and its fit.
  Widget _stacked(List<_Fit> fit, bool empty, Widget summary, Widget field) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(flex: 3, child: field),
          const SizedBox(height: 12),
          summary,
          const SizedBox(height: 4),
          Expanded(
            flex: 2,
            child: ListView(
              children: [
                for (final verse in fit)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      verse.label.isEmpty ? 'Extra translation' : verse.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: _VerseStatus(fit: verse, empty: empty),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// How a verse's translation fits, in words: "4 of 4 lines", or what's off.
class _VerseStatus extends StatelessWidget {
  const _VerseStatus({required this.fit, required this.empty});

  final _Fit fit;
  final bool empty;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    String lines(int n) => '$n ${n == 1 ? 'line' : 'lines'}';
    final fits = fit.lines == fit.translated;
    final (text, color, icon) = empty
        ? (lines(fit.lines), colors.onSurfaceVariant, null)
        : fit.lines == 0
        ? (
            'Extra verse in the translation: ${lines(fit.translated)}',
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
            '${lines(fit.lines)}, the translation has ${fit.translated}',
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

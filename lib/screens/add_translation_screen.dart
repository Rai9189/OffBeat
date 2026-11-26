import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../core/utils/lrc_parser.dart';

/// Takes a translation pasted as one block and slots its lines in under
/// the lyrics, verse by verse. Shows which verses don't line up before
/// anything changes. Returns the new lyrics, or null when left.
class AddTranslationScreen extends StatefulWidget {
  const AddTranslationScreen({super.key, required this.lyrics});

  final String lyrics;

  static Route<String> route(String lyrics) =>
      MaterialPageRoute(builder: (_) => AddTranslationScreen(lyrics: lyrics));

  @override
  State<AddTranslationScreen> createState() => _AddTranslationScreenState();
}

class _AddTranslationScreenState extends State<AddTranslationScreen> {
  final _translation = TextEditingController();
  late final bool _synced = parseLrc(widget.lyrics).isNotEmpty;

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
        return Scaffold(
          appBar: AppBar(
            title: const Text('Add translation'),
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
          ),
          body: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 3,
                    child: TextField(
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
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    empty
                        ? 'Lines per verse'
                        : off == 0
                        ? 'Every line has its translation'
                        : off == 1
                        ? "1 verse doesn't match. Join or split lines of "
                              'the translation until it does.'
                        : "$off verses don't match. Join or split lines of "
                              'the translation until they do.',
                    style: TextStyle(
                      color: empty || off == 0
                          ? colors.onSurfaceVariant
                          : colors.error,
                    ),
                  ),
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
                              verse.label.isEmpty
                                  ? 'Extra translation'
                                  : verse.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  '${verse.lines} ↔ ${verse.translated}',
                                  style: const TextStyle(
                                    fontFeatures: [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                if (!empty)
                                  verse.lines == verse.translated
                                      ? Icon(
                                          Icons.check_rounded,
                                          size: 18,
                                          color: colors.primary,
                                        )
                                      : Icon(
                                          Icons.warning_amber_rounded,
                                          size: 18,
                                          color: colors.error,
                                        ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

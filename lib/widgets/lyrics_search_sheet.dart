import 'dart:io';

import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../core/utils/lrc_parser.dart';
import 'dialogs.dart';
import 'empty_state.dart';
import 'glass.dart';
import 'loading.dart';
import 'sheet_search.dart';
import '../core/utils/format_duration.dart';
import '../screens/google_lyrics_screen.dart';
import '../services/audio_permission.dart';
import '../services/lyrics_search.dart';

/// Searches lyrics online and returns the picked text, or null. With
/// [original], only lyrics in the song's own script (not romaji) show, as
/// when replacing romaji with the original lyrics; it can be switched.
Future<String?> showLyricsSearch(
  BuildContext context,
  String query, {
  Duration? songDuration,
  bool original = false,
}) => showGlassSheet<String>(
  context: context,
  builder: (_) => SizedBox(
    height: MediaQuery.sizeOf(context).height * 0.85,
    child: _LyricsSearch(
      initialQuery: query,
      songDuration: songDuration,
      original: original,
    ),
  ),
);

/// [picked] lyrics to replace [old] with, keeping the translation [old]
/// has when it fits line for line. When it doesn't, asks first; null when
/// left. [droppedTranslation]: the translation didn't come along.
Future<({String text, bool droppedTranslation})?> replaceLyrics(
  BuildContext context, {
  required String old,
  required String picked,
}) async {
  final translations = lyricTranslations(old);
  if (translations == null) return (text: picked, droppedTranslation: false);
  final carried = withTranslations(picked, translations);
  if (carried != null) return (text: carried, droppedTranslation: false);
  final replace = await showConfirmDialog(
    context,
    title: "Translation won't fit",
    message:
        'These lyrics have a different number of lines, so your translation '
        "can't move over. You can add it again with Add translation.",
    confirmLabel: 'Replace anyway',
  );
  return replace ? (text: picked, droppedTranslation: true) : null;
}

class _LyricsSearch extends StatefulWidget {
  const _LyricsSearch({
    required this.initialQuery,
    this.songDuration,
    this.original = false,
  });

  final String initialQuery;

  /// Results within a few seconds of it are marked as a match.
  final Duration? songDuration;

  final bool original;

  @override
  State<_LyricsSearch> createState() => _LyricsSearchState();
}

class _LyricsSearchState extends State<_LyricsSearch> {
  late final _query = TextEditingController(text: widget.initialQuery);
  late Future<List<LyricsResult>> _results = searchLyrics(widget.initialQuery);

  /// Only lyrics in the song's own script, for replacing romaji.
  late bool _original = widget.original;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _search() => setState(() => _results = searchLyrics(_query.text));

  bool _sameLength(Duration? duration) {
    final song = widget.songDuration;
    if (song == null || duration == null) return false;
    return (song - duration).abs() <= const Duration(seconds: 3);
  }

  Future<void> _openGoogle() async {
    final query = '${_query.text} lyrics';
    // The in-app browser only exists on Android; elsewhere use the browser
    // and paste the lyrics by hand.
    if (!Platform.isAndroid) {
      await openUrl(
        'https://www.google.com/search?q=${Uri.encodeQueryComponent(query)}',
      );
      return;
    }
    final lyrics = await Navigator.of(context)
        .push(GoogleLyricsScreen.route(query));
    if (lyrics != null && mounted) Navigator.of(context).pop(lyrics);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        SheetSearchField(controller: _query, onSearch: _search),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
          child: Align(
            alignment: Alignment.centerLeft,
            child: FilterChip(
              label: const Text('Original script'),
              tooltip:
                  'Only lyrics in Japanese, Korean, ... letters, not romaji',
              selected: _original,
              onSelected: (on) => setState(() => _original = on),
            ),
          ),
        ),
        Expanded(
          child: FutureBuilder(
            future: _results,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const _LyricsSkeleton();
              }
              if (snapshot.hasError) {
                // LRCLIB answers 503 now and then when it is busy.
                return EmptyState(
                  icon: Icons.wifi_off_outlined,
                  title: "Couldn't search",
                  hint:
                      'Check your internet connection, or try again '
                      'in a moment.',
                  action: FilledButton.tonal(
                    onPressed: _search,
                    child: const Text('Try again'),
                  ),
                );
              }
              final results = _original
                  ? originalScriptResults(snapshot.data!, widget.songDuration)
                  : snapshot.data!;
              if (results.isEmpty) {
                return EmptyState(
                  icon: Icons.lyrics_outlined,
                  title: _original
                      ? 'No original lyrics found'
                      : 'No lyrics found',
                  hint: 'Try other words, or look on Google.',
                );
              }
              return ListView.builder(
                itemCount: results.length,
                itemBuilder: (context, index) {
                  final result = results[index];
                  final details = [
                    result.artist,
                    ?result.album,
                    if (result.duration case final duration?)
                      formatDuration(duration),
                  ].join(' · ');
                  return ListTile(
                    title: Text(
                      result.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    // In the song's own script, its first line shows which
                    // version it is.
                    subtitle: Text(
                      [
                        details,
                        if (_original)
                          ?stripLrc(result.lyrics)
                              .where((l) => l.isNotEmpty)
                              .firstOrNull,
                      ].join('\n'),
                      maxLines: _original ? 2 : 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        _Badge(
                          result.synced ? 'Synced' : 'Plain',
                          strong: result.synced,
                        ),
                        if (_sameLength(result.duration))
                          const _Badge('Same length', check: true),
                      ],
                    ),
                    onTap: () => Navigator.of(context).pop(result.lyrics),
                  );
                },
              );
            },
          ),
        ),
        GooglePill(label: 'Google', onPressed: _openGoogle),
      ],
    );
  }
}

/// "Synced" in the accent with a dot, "Same length" with a tick, "Plain"
/// quiet: the best match stands out.
class _Badge extends StatelessWidget {
  const _Badge(this.text, {this.strong = false, this.check = false});

  final String text;
  final bool strong, check;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final color = strong || check ? colors.primary : colors.onSurfaceVariant;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (strong)
          Container(
            width: 6,
            height: 6,
            margin: const EdgeInsets.only(right: 4),
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
        if (check)
          Padding(
            padding: const EdgeInsets.only(right: 2),
            child: Icon(Icons.check_rounded, size: 14, color: color),
          ),
        Text(
          text,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(color: color),
        ),
      ],
    );
  }
}

/// Grey title and detail lines where the results will appear.
class _LyricsSkeleton extends StatelessWidget {
  const _LyricsSkeleton();

  @override
  Widget build(BuildContext context) => ListView.builder(
    physics: const NeverScrollableScrollPhysics(),
    itemCount: 8,
    itemBuilder: (_, index) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Uneven widths, so it reads as text, not a table.
                FractionallySizedBox(
                  widthFactor: const [0.6, 0.45, 0.7, 0.5][index % 4],
                  child: const Skeleton(height: 14),
                ),
                const SizedBox(height: 6),
                FractionallySizedBox(
                  widthFactor: const [0.8, 0.65, 0.55, 0.75][index % 4],
                  child: const Skeleton(height: 10),
                ),
              ],
            ),
          ),
          const SizedBox(width: 24),
          const Skeleton(width: 44, height: 10),
        ],
      ),
    ),
  );
}

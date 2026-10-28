import 'dart:io';

import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../core/utils/format_duration.dart';
import '../screens/google_lyrics_screen.dart';
import '../services/audio_permission.dart';
import '../services/lyrics_search.dart';

/// Searches lyrics online and returns the picked text, or null.
Future<String?> showLyricsSearch(
  BuildContext context,
  String query, {
  Duration? songDuration,
}) => showModalBottomSheet<String>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  builder: (_) => SizedBox(
    height: MediaQuery.sizeOf(context).height * 0.85,
    child: _LyricsSearch(initialQuery: query, songDuration: songDuration),
  ),
);

class _LyricsSearch extends StatefulWidget {
  const _LyricsSearch({required this.initialQuery, this.songDuration});

  final String initialQuery;

  /// Results within a few seconds of it are marked as a match.
  final Duration? songDuration;

  @override
  State<_LyricsSearch> createState() => _LyricsSearchState();
}

class _LyricsSearchState extends State<_LyricsSearch> {
  late final _query = TextEditingController(text: widget.initialQuery);
  late Future<List<LyricsResult>> _results = searchLyrics(widget.initialQuery);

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
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: TextField(
            controller: _query,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _search(),
            decoration: InputDecoration(
              hintText: 'Artist and title',
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(
                tooltip: 'Search',
                icon: const Icon(Icons.search_rounded),
                onPressed: _search,
              ),
            ),
          ),
        ),
        Expanded(
          child: FutureBuilder(
            future: _results,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError) {
                return _Message(
                  "Couldn't search. Check your internet connection.\n"
                  '${snapshot.error}',
                );
              }
              final results = snapshot.data!;
              if (results.isEmpty) {
                return const _Message(
                  'No lyrics found. Try other words or Google.',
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
                    subtitle: Text(
                      details,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: Wrap(
                      spacing: 4,
                      children: [
                        if (_sameLength(result.duration))
                          const _Badge('Same length'),
                        _Badge(result.synced ? 'Synced' : 'Plain'),
                      ],
                    ),
                    onTap: () => Navigator.of(context).pop(result.lyrics),
                  );
                },
              );
            },
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: OutlinedButton.icon(
              onPressed: _openGoogle,
              icon: const Icon(Icons.travel_explore_rounded),
              label: const Text('Not here? Search Google'),
            ),
          ),
        ),
      ],
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    decoration: BoxDecoration(
      color: context.colors.surfaceContainer,
      borderRadius: BorderRadius.circular(Radii.small),
    ),
    child: Text(text, style: Theme.of(context).textTheme.labelSmall),
  );
}

class _Message extends StatelessWidget {
  const _Message(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Text(text, textAlign: TextAlign.center),
    ),
  );
}

import 'dart:convert';
import 'dart:io';

import '../core/utils/lrc_parser.dart';
import 'cover_search.dart';
import 'romanizer.dart';

/// Lyrics found online for one song.
typedef LyricsResult = ({
  String title,
  String artist,
  String? album,
  Duration? duration,
  String lyrics,
  bool synced,
});

/// Finds lyrics for [query] in LRCLIB (free, no account), which has synced
/// LRC lyrics for many songs.
Future<List<LyricsResult>> searchLyrics(String query) async {
  final uri = Uri.https('lrclib.net', '/api/search', {'q': query});
  // LRCLIB asks apps to say who they are.
  Future<List<int>> download() =>
      downloadBytes(uri.toString(), userAgent: 'OffBeat music player');
  List<int> bytes;
  try {
    bytes = await download();
  } on HttpException catch (e) {
    // LRCLIB answers 503 when busy and asks to retry in a moment.
    if (e.message != 'HTTP 503') rethrow;
    await Future<void>.delayed(const Duration(seconds: 2));
    bytes = await download();
  }
  return parseLrclibResults(utf8.decode(bytes));
}

/// Results with lyrics in an LRCLIB search response; synced lyrics are
/// preferred over plain ones.
List<LyricsResult> parseLrclibResults(String json) => [
  for (final item in (jsonDecode(json) as List).cast<Map<String, dynamic>>())
    if (_text(item['syncedLyrics']) ?? _text(item['plainLyrics'])
        case final lyrics?)
      (
        title: item['trackName'] as String? ?? '',
        artist: item['artistName'] as String? ?? '',
        album: _text(item['albumName']),
        duration: switch (item['duration']) {
          final num seconds => Duration(milliseconds: (seconds * 1000).round()),
          _ => null,
        },
        lyrics: lyrics,
        synced: _text(item['syncedLyrics']) != null,
      ),
];

String? _text(Object? value) =>
    value is String && value.trim().isNotEmpty ? value.trim() : null;

/// Only [results] written in the song's own script (Japanese, Korean, ...)
/// rather than in Latin letters, the closest to [songDuration] first, then
/// synced before plain: for replacing romaji with the original lyrics.
List<LyricsResult> originalScriptResults(
  List<LyricsResult> results,
  Duration? songDuration,
) {
  int off(LyricsResult r) => songDuration == null || r.duration == null
      ? 1 << 30
      : (songDuration - r.duration!).abs().inSeconds;
  return [
    for (final result in results)
      if (hasForeignScript(stripLrc(result.lyrics))) result,
  ]..sort((a, b) {
    // Within a few seconds counts as the same length.
    int length(LyricsResult r) => off(r) <= 3 ? 0 : off(r);
    final byLength = length(a).compareTo(length(b));
    if (byLength != 0) return byLength;
    if (a.synced != b.synced) return a.synced ? -1 : 1;
    return off(a).compareTo(off(b));
  });
}

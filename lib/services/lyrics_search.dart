import 'dart:convert';
import 'dart:io';

import 'cover_search.dart';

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

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/services/lyrics_search.dart';

void main() {
  test('prefers synced lyrics and skips results without lyrics', () {
    final json = jsonEncode([
      {
        'trackName': 'Song',
        'artistName': 'Artist',
        'albumName': 'Album',
        'duration': 201.5,
        'plainLyrics': 'Words',
        'syncedLyrics': '[00:01.00] Words',
      },
      {'trackName': 'Plain', 'artistName': 'A', 'plainLyrics': 'Only text'},
      {'trackName': 'Instrumental', 'artistName': 'A', 'instrumental': true},
    ]);

    final results = parseLrclibResults(json);

    expect(results, hasLength(2));
    expect(results[0].lyrics, '[00:01.00] Words');
    expect(results[0].synced, isTrue);
    expect(results[0].duration, const Duration(milliseconds: 201500));
    expect(results[1].lyrics, 'Only text');
    expect(results[1].synced, isFalse);
    expect(results[1].album, isNull);
  });

  test('original lyrics: only the own script, closest length first', () {
    LyricsResult result(
      String title,
      String lyrics,
      int seconds,
      bool synced,
    ) => (
      title: title,
      artist: 'Ricky',
      album: null,
      duration: Duration(seconds: seconds),
      lyrics: lyrics,
      synced: synced,
    );
    final results = originalScriptResults([
      result('Romaji', 'negai tsuzukeru nara', 268, true),
      result('TV size', '願い続けるなら', 90, true),
      result('Plain', '願い続けるなら', 267, false),
      result('Synced', '[00:10.00]願い続けるなら', 270, true),
    ], const Duration(seconds: 268));
    expect([for (final r in results) r.title], ['Synced', 'Plain', 'TV size']);
  });
}

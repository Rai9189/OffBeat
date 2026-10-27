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
}

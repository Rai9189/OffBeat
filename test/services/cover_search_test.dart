import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/services/cover_search.dart';

void main() {
  test('turns an iTunes response into big covers, one per album', () {
    final json = jsonEncode({
      'results': [
        {
          'artistName': 'Artist',
          'collectionName': 'Album',
          'artworkUrl100': 'https://is1.mzstatic.com/a/100x100bb.jpg',
        },
        {
          'artistName': 'Artist',
          'collectionName': 'Album',
          'artworkUrl100': 'https://is1.mzstatic.com/a/100x100bb.jpg',
        },
        {'artistName': 'No cover'},
      ],
    });

    final covers = parseItunesCovers(json);

    expect(covers, hasLength(1));
    expect(covers.single.full, 'https://is1.mzstatic.com/a/1000x1000bb.jpg');
    expect(covers.single.thumbnail, 'https://is1.mzstatic.com/a/300x300bb.jpg');
    expect(covers.single.label, 'Artist · Album');
  });

  test('decodes data URLs without a download', () async {
    final bytes = await downloadBytes('data:image/png;base64,iVBORw==');
    expect(bytes, base64Decode('iVBORw=='));
    expect(imageMimeType(bytes), 'image/png');
    expect(
      imageMimeType(Uint8List.fromList([0xFF, 0xD8, 0xFF, 0])),
      'image/jpeg',
    );
  });

  test('search query drops bracketed extras', () {
    expect(
      searchQuery(
        'AyeLyrics',
        'Air Supply - Two Less Lonely People in the World (Lyrics)',
      ),
      'AyeLyrics Air Supply - Two Less Lonely People in the World',
    );
    expect(searchQuery('', 'Song [Official Video] (HD)'), 'Song');
  });
}

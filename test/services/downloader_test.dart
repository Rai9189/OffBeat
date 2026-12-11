import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/core/utils/friendly_error.dart';
import 'package:offbeat/services/downloader.dart';

void main() {
  test('checksums are found by file name, or the only one', () {
    final sums =
        '${'a' * 64}  yt-dlp\n'
        '${'b' * 64}  yt-dlp.exe\n';
    expect(sumFor(sums, 'yt-dlp.exe'), 'b' * 64);
    expect(
      sumFor('Algorithm : SHA256\nHash      : ${'C' * 64}', null),
      'c' * 64,
    );
    expect(sumFor(sums, 'deno.exe'), isNull);
  });

  test('search results put the official audio first', () {
    final results = rankResults(
      parseSearch(
        jsonEncode({
          'entries': [
            {
              'id': 'a',
              'title': 'Kakusei (Official Video)',
              'channel': 'Ricky',
            },
            {
              'id': 'b',
              'title': 'Kakusei',
              'channel': 'Ricky - Topic',
              'duration': 268,
            },
            {
              'id': 'c',
              'title': 'Kakusei (Official Audio)',
              'channel': 'Label',
            },
          ],
        }),
      ),
    );
    expect(
      [for (final r in results) r.title],
      ['Kakusei', 'Kakusei (Official Audio)', 'Kakusei (Official Video)'],
    );
    expect(results.first.duration, const Duration(seconds: 268));
    expect(results.first.url, 'https://www.youtube.com/watch?v=b');
  });

  test('progress lines read as a fraction', () {
    expect(parsePercent(' 45.3%'), closeTo(0.453, 1e-9));
    expect(parsePercent('100%'), 1.0);
    expect(parsePercent('[youtube] Extracting URL'), isNull);
  });

  test("yt-dlp's errors read as words for the user", () {
    // What yt-dlp says with the Wi-Fi off.
    expect(
      errorOf(
        'ERROR: [youtube] abc123: Unable to download API page: <urlopen '
        'error [Errno 11001] getaddrinfo failed> (caused by '
        "TransportError('<urlopen error [Errno 11001] getaddrinfo "
        "failed>'))",
      ),
      offlineReason,
    );
    expect(
      errorOf('WARNING: x\nERROR: [youtube] abc123: Video unavailable'),
      "This video isn't available.",
    );
    expect(
      errorOf(
        'ERROR: [youtube] abc: Private video. Sign in if you\'ve been '
        'granted access to this video',
      ),
      "This video isn't available.",
    );
    expect(
      errorOf('ERROR: [youtube] abc: Sign in to confirm your age.'),
      contains('age-restricted'),
    );
    expect(
      errorOf("ERROR: Unsupported URL: https://example.com/"),
      contains("isn't supported"),
    );
    expect(
      errorOf(
        'ERROR: unable to download video data: HTTP Error 403: '
        'Forbidden',
      ),
      contains('refused'),
    );
    // Unknown, or nothing said: never the raw text.
    expect(
      errorOf('ERROR: [generic] weird internal KeyError: x'),
      startsWith('Check the link'),
    );
    expect(errorOf(''), startsWith('Check the link'));
  });

  group('tags', () {
    test("the song's own details win", () {
      final tags = tagsFromInfo({
        'title': 'Ricky - Kakusei (Official Video)',
        'track': 'Kakusei',
        'artists': ['Ricky'],
        'album': 'Song Collection',
      });
      expect(tags, (
        title: 'Kakusei',
        artist: 'Ricky',
        album: 'Song Collection',
      ));
    });

    test('"Artist - Title" in the video title', () {
      final tags = tagsFromInfo({
        'title': 'Ricky - Kakusei [Official Music Video]',
        'channel': 'Some Label',
      });
      expect(tags, (title: 'Kakusei', artist: 'Ricky', album: null));
    });

    test('else the channel, without " - Topic"', () {
      final tags = tagsFromInfo({
        'title': 'Kakusei (Lyrics)',
        'channel': 'Ricky - Topic',
      });
      expect(tags, (title: 'Kakusei', artist: 'Ricky', album: null));
    });
  });

  test('file names lose what Windows forbids', () {
    expect(safeFileName('AC/DC: Back?  In "Black". '), 'ACDC Back In Black');
    expect(safeFileName('???'), 'Download');
  });

  test('the thumbnail closest to 360 px wide is used', () {
    final results = parseSearch(
      jsonEncode({
        'entries': [
          {
            'id': 'a',
            'title': 'Song',
            'thumbnails': [
              {'url': 'small.jpg', 'width': 168},
              {'url': 'medium.jpg', 'width': 336},
              {'url': 'big.jpg', 'width': 720},
            ],
          },
        ],
      }),
    );
    expect(results.single.thumbnail, 'medium.jpg');
    expect(isAudioOnly(results.single), isFalse);
  });
}

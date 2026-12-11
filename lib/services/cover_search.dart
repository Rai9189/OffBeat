import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'windows_curl.dart';

/// One cover found online: a small picture for the grid, a big one to save.
typedef CoverResult = ({String thumbnail, String full, String label});

/// Finds album covers for [query] in the iTunes catalog (free, no account).
Future<List<CoverResult>> searchCovers(String query) async {
  final uri = Uri.https('itunes.apple.com', '/search', {
    'term': query,
    'media': 'music',
    'entity': 'song',
    'limit': '40',
  });
  return parseItunesCovers(utf8.decode(await downloadBytes(uri.toString())));
}

/// Covers in an iTunes search response, without duplicates (songs from the
/// same album share a cover).
List<CoverResult> parseItunesCovers(String json) {
  final results = (jsonDecode(json) as Map<String, dynamic>)['results'] as List;
  final seen = <String>{};
  return [
    for (final item in results.cast<Map<String, dynamic>>())
      if (item['artworkUrl100'] case final String small when seen.add(small))
        (
          // The size is part of the URL; Apple serves any size up to the
          // original.
          thumbnail: small.replaceFirst('100x100bb', '300x300bb'),
          full: small.replaceFirst('100x100bb', '1000x1000bb'),
          label: [
            item['artistName'],
            item['collectionName'],
          ].whereType<String>().join(' · '),
        ),
  ];
}

/// Search words for a song, without bracketed extras like "(Lyrics)" or
/// "[Official Video]" that downloaded songs often carry and that make
/// searches find nothing.
String searchQuery(String artist, String title) => '$artist $title'
    .replaceAll(RegExp(r'\([^)]*\)|\[[^\]]*\]'), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// Downloads [url], or decodes it when it is a `data:` URL (Google Images
/// shows some pictures that way).
Future<Uint8List> downloadBytes(String url, {String? userAgent}) async {
  final uri = Uri.parse(url);
  if (uri.scheme == 'data') return uri.data!.contentAsBytes();
  try {
    return await _dartBytes(uri, userAgent);
  } catch (error) {
    if (!curlCanHelp(error)) rethrow;
    return curlBytes(url, userAgent: userAgent);
  }
}

Future<Uint8List> _dartBytes(Uri uri, String? userAgent) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  try {
    final request = await client.getUrl(uri);
    if (userAgent != null) request.headers.set('User-Agent', userAgent);
    final response = await request.close();
    if (response.statusCode != HttpStatus.ok) {
      throw HttpException('HTTP ${response.statusCode}', uri: uri);
    }
    final builder = BytesBuilder(copy: false);
    await response.forEach(builder.add);
    return builder.takeBytes();
  } finally {
    client.close();
  }
}

/// The MIME type of an image, from its first bytes.
String imageMimeType(Uint8List bytes) =>
    bytes.length > 3 && bytes[0] == 0x89 && bytes[1] == 0x50
    ? 'image/png'
    : 'image/jpeg';

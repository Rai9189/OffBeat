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

/// The most [downloadBytes] takes unless told otherwise: far more than any
/// picture or lyrics page, so a wrong address can't fill the memory.
const defaultMaxDownload = 25 << 20;

/// Downloads [url], or decodes it when it is a `data:` URL (Google Images
/// shows some pictures that way). Only web and data addresses; anything
/// over [maxBytes] fails.
Future<Uint8List> downloadBytes(
  String url, {
  String? userAgent,
  int maxBytes = defaultMaxDownload,
}) async {
  final uri = Uri.tryParse(url);
  final scheme = uri?.scheme.toLowerCase();
  if (uri == null || !const {'http', 'https', 'data'}.contains(scheme)) {
    throw const FormatException("That isn't a web address.");
  }
  if (scheme == 'data') {
    final data = uri.data;
    if (data == null) {
      throw const FormatException("That picture can't be read.");
    }
    final bytes = data.contentAsBytes();
    if (bytes.length > maxBytes) throw const _TooBig();
    return bytes;
  }
  try {
    return await _dartBytes(uri, userAgent, maxBytes);
  } catch (error) {
    if (!curlCanHelp(error)) rethrow;
    return curlBytes(url, userAgent: userAgent, maxBytes: maxBytes);
  }
}

/// A download bigger than allowed.
class _TooBig extends HttpException {
  const _TooBig() : super('The download is far bigger than expected.');
}

Future<Uint8List> _dartBytes(Uri uri, String? userAgent, int maxBytes) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  try {
    final request = await client.getUrl(uri);
    if (userAgent != null) request.headers.set('User-Agent', userAgent);
    final response = await request.close();
    if (response.statusCode != HttpStatus.ok) {
      throw HttpException('HTTP ${response.statusCode}', uri: uri);
    }
    if (response.contentLength > maxBytes) throw const _TooBig();
    final builder = BytesBuilder(copy: false);
    await for (final chunk in response) {
      builder.add(chunk);
      if (builder.length > maxBytes) throw const _TooBig();
    }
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

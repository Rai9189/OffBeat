import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../core/utils/lrc_parser.dart';

/// Loads synced lyrics from an `.lrc` file next to the song with the same
/// name (`Song.mp3` → `Song.lrc`). Returns an empty list when there is none.
Future<List<LyricLine>> loadLyrics(String songPath) async {
  final base = p.withoutExtension(songPath);
  for (final ext in const ['.lrc', '.LRC', '.Lrc']) {
    final file = File('$base$ext');
    if (!await file.exists()) continue;
    try {
      final bytes = await file.readAsBytes();
      return parseLrc(_decode(bytes));
    } on FileSystemException {
      return const [];
    }
  }
  return const [];
}

/// Most .lrc files are UTF-8; fall back to Latin-1 for older ones.
String _decode(List<int> bytes) {
  try {
    return utf8.decode(bytes);
  } on FormatException {
    return latin1.decode(bytes);
  }
}

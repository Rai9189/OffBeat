import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:path/path.dart' as p;

import '../core/utils/lrc_parser.dart';
import '../models/song.dart';
import 'tag_writer.dart';

/// A song's lyrics and where they came from.
class Lyrics {
  const Lyrics(this.text, {this.lrcPath});

  static const none = Lyrics('');

  /// LRC (synced) or plain text.
  final String text;

  /// The `.lrc` file the lyrics came from; null when they are stored inside
  /// the song file. Edits are saved back to the same place.
  final String? lrcPath;

  /// Synced lines; empty for plain lyrics.
  List<LyricLine> get lines => parseLrc(text);

  bool get isEmpty => text.trim().isEmpty;
}

/// Loads lyrics from an `.lrc` file next to the song with the same name
/// (`Song.mp3` → `Song.lrc`), or else from the lyrics inside the file.
Future<Lyrics> loadLyrics(String songPath) async {
  // Online songs have no file to read lyrics from.
  if (songPath.startsWith(Song.youtubePrefix)) return Lyrics.none;
  final base = p.withoutExtension(songPath);
  for (final ext in const ['.lrc', '.LRC', '.Lrc']) {
    final file = File('$base$ext');
    if (!await file.exists()) continue;
    try {
      return Lyrics(_decode(await file.readAsBytes()), lrcPath: file.path);
    } on FileSystemException {
      return Lyrics.none;
    }
  }
  try {
    final text = await Isolate.run(() => readTags(songPath).lyrics);
    return text == null ? Lyrics.none : Lyrics(text);
  } catch (_) {
    return Lyrics.none;
  }
}

/// Most .lrc files are UTF-8; fall back to Latin-1 for older ones.
String _decode(List<int> bytes) {
  try {
    return utf8.decode(bytes);
  } on FormatException {
    return latin1.decode(bytes);
  }
}

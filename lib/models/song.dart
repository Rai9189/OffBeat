import 'package:path/path.dart' as p;

/// One MP3 file in the library.
///
/// For now the title comes from the file name. Week 3 adds ID3 tags
/// (artist, album, duration, cover).
class Song {
  const Song({required this.path, required this.title});

  factory Song.fromPath(String path) {
    return Song(path: path, title: p.basenameWithoutExtension(path));
  }

  /// Absolute path to the file. Also used as the song's unique id.
  final String path;

  final String title;

  /// Name of the folder the file is in, e.g. `Download`.
  String get folderName => p.basename(p.dirname(path));

  @override
  bool operator ==(Object other) => other is Song && other.path == path;

  @override
  int get hashCode => path.hashCode;

  @override
  String toString() => 'Song($path)';
}

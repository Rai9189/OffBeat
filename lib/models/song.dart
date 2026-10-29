import 'package:path/path.dart' as p;

/// One MP3 file in the library.
class Song {
  const Song({
    required this.path,
    required this.title,
    this.version,
    this.artist = unknownArtist,
    this.album,
    this.duration,
    this.coverPath,
    this.addedAt,
    this.isFavorite = false,
    this.year,
    this.size,
    this.playCount = 0,
  });

  /// Song with only the file name as title, used when the file has no tags.
  factory Song.fromPath(String path) {
    return Song(path: path, title: p.basenameWithoutExtension(path));
  }

  static const unknownArtist = 'Unknown artist';

  /// Absolute path to the file. Also used as the song's unique id.
  final String path;

  final String title;

  /// Which take of the song this is, e.g. "Remix" or "Sped up".
  final String? version;

  final String artist;
  final String? album;
  final Duration? duration;

  /// Cover image saved in the app cache, or null when the file has none.
  final String? coverPath;

  /// When the song first showed up in a scan. Null until saved.
  final DateTime? addedAt;

  final bool isFavorite;

  final int? year;

  /// File size in bytes; null for songs saved before sizes were read.
  final int? size;

  /// Plays of at least 30 seconds (or to the end of shorter songs).
  final int playCount;

  Song copyWith({bool? isFavorite}) => Song(
    path: path,
    title: title,
    version: version,
    artist: artist,
    album: album,
    duration: duration,
    coverPath: coverPath,
    addedAt: addedAt,
    isFavorite: isFavorite ?? this.isFavorite,
    year: year,
    size: size,
    playCount: playCount,
  );

  /// Name of the folder the file is in, e.g. `Download`.
  String get folderName => p.basename(p.dirname(path));

  @override
  bool operator ==(Object other) => other is Song && other.path == path;

  @override
  int get hashCode => path.hashCode;

  @override
  String toString() => 'Song($path)';
}

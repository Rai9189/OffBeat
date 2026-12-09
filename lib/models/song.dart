import 'package:path/path.dart' as p;

/// One MP3 file in the library.
class Song {
  const Song({
    required this.path,
    required this.title,
    this.version,
    this.artist = unknownArtist,
    this.featuring,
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

  /// [name] without the " - Topic" YouTube adds to its automatic artist
  /// channels, which downloaders copy into the tags.
  static String tidyName(String name) {
    final tidy = name.replaceFirst(RegExp(r'\s+-\s+Topic$'), '').trim();
    return tidy.isEmpty ? name : tidy;
  }

  /// The artist as shown: "Jennifer Lopez ft. Pitbull" when others sing
  /// along. Lists and the Artists page group by [artist] alone.
  String get artistLine =>
      featuring == null ? artist : '$artist ft. ${featuring!}';

  /// The second line under a title: version, artist and album, skipping the
  /// album when it only repeats the artist.
  String get details => [
    ?version,
    artistLine,
    if (album != null && album!.toLowerCase() != artist.toLowerCase()) album!,
  ].join(' · ');

  /// For files without an artist tag, whose title (often the file name) reads
  /// "Artist - Title": the two parts. Null when it doesn't look like that.
  static ({String artist, String title})? splitTitle(String title) {
    final match = RegExp(r'^(.+?)\s+[-–—]\s+(.+)$').firstMatch(title.trim());
    if (match == null) return null;
    return (artist: match[1]!.trim(), title: match[2]!.trim());
  }

  /// Absolute path to the file. Also used as the song's unique id.
  final String path;

  final String title;

  /// Which take of the song this is, e.g. "Remix" or "Sped up".
  final String? version;

  final String artist;

  /// Who sings along with [artist], e.g. "Pitbull". Only shown, after the
  /// artist; the song still belongs to [artist] alone.
  final String? featuring;

  final String? album;
  final Duration? duration;

  /// Cover image saved in the app cache, or null when there is none.
  final String? coverPath;

  /// When the song first showed up in a scan. Null until saved.
  final DateTime? addedAt;

  final bool isFavorite;

  final int? year;

  /// File size in bytes; null for songs saved before sizes were read.
  final int? size;

  /// Plays of at least 30 seconds (or to the end of shorter songs).
  final int playCount;

  Song copyWith({bool? isFavorite, String? coverPath}) => Song(
    path: path,
    title: title,
    version: version,
    artist: artist,
    featuring: featuring,
    album: album,
    duration: duration,
    coverPath: coverPath ?? this.coverPath,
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

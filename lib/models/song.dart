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

  /// [name] without the " - Topic" YouTube adds to its automatic artist
  /// channels, which downloaders copy into the tags.
  static String tidyName(String name) {
    final tidy = name.replaceFirst(RegExp(r'\s+-\s+Topic$'), '').trim();
    return tidy.isEmpty ? name : tidy;
  }

  /// The second line under a title: version, artist and album, skipping the
  /// album when it only repeats the artist.
  String get details => [
    ?version,
    artist,
    if (album != null && album!.toLowerCase() != artist.toLowerCase()) album!,
  ].join(' · ');

  /// For files without an artist tag, whose title (often the file name) reads
  /// "Artist - Title": the two parts. Null when it doesn't look like that.
  static ({String artist, String title})? splitTitle(String title) {
    final match = RegExp(r'^(.+?)\s+[-–—]\s+(.+)$').firstMatch(title.trim());
    if (match == null) return null;
    return (artist: match[1]!.trim(), title: match[2]!.trim());
  }

  /// Absolute path to the file, or `youtube:<video id>` for a song played
  /// from YouTube. Also used as the song's unique id.
  final String path;

  /// The path prefix of songs that stream from YouTube.
  static const youtubePrefix = 'youtube:';

  /// A YouTube video as a song: [thumbnail] stands in for the cover.
  factory Song.youtube({
    required String videoId,
    required String title,
    required String channel,
    Duration? duration,
    String? thumbnail,
  }) {
    // Music videos are often titled "Artist - Title"; use that over the
    // channel name when it's there.
    final split = splitTitle(title);
    return Song(
      path: '$youtubePrefix$videoId',
      title: split?.title ?? title,
      artist: split?.artist ?? channel,
      duration: duration,
      coverPath: thumbnail,
    );
  }

  /// Streams from YouTube instead of playing a file on the device.
  bool get isOnline => path.startsWith(youtubePrefix);

  /// The YouTube video id of an online song, else null.
  String? get videoId => isOnline ? path.substring(youtubePrefix.length) : null;

  final String title;

  /// Which take of the song this is, e.g. "Remix" or "Sped up".
  final String? version;

  final String artist;
  final String? album;
  final Duration? duration;

  /// Cover image saved in the app cache (an `https://` address for online
  /// songs), or null when there is none.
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

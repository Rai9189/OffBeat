/// A user-made playlist. The songs themselves are loaded separately, in
/// playlist order.
class Playlist {
  const Playlist({
    required this.id,
    required this.name,
    required this.createdAt,
    this.songCount = 0,
    this.coverPath,
    this.ownCover = false,
  });

  final int id;
  final String name;
  final DateTime createdAt;
  final int songCount;

  /// The cover of the first song that has one; null shows the logo.
  final String? coverPath;

  /// Whether [coverPath] is one the user chose rather than the first
  /// song's.
  final bool ownCover;
}

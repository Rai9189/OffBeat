/// A user-made playlist. The songs themselves are loaded separately, in
/// playlist order.
class Playlist {
  const Playlist({
    required this.id,
    required this.name,
    required this.createdAt,
    this.songCount = 0,
  });

  final int id;
  final String name;
  final DateTime createdAt;
  final int songCount;
}

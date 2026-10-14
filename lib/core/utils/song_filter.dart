import '../../models/song.dart';

/// How the library list is ordered.
enum SongSort {
  title('Title'),
  artist('Artist'),
  recentlyAdded('Recently added');

  const SongSort(this.label);

  final String label;
}

/// Songs whose title or artist contains [query] (case-insensitive), in the
/// order given by [sort].
List<Song> filterAndSortSongs(List<Song> songs, String query, SongSort sort) {
  final needle = query.trim().toLowerCase();
  final result = [
    for (final song in songs)
      if (needle.isEmpty ||
          song.title.toLowerCase().contains(needle) ||
          song.artist.toLowerCase().contains(needle))
        song,
  ];

  int byTitle(Song a, Song b) =>
      a.title.toLowerCase().compareTo(b.title.toLowerCase());

  switch (sort) {
    case SongSort.title:
      result.sort(byTitle);
    case SongSort.artist:
      result.sort((a, b) {
        final byArtist = a.artist.toLowerCase().compareTo(
          b.artist.toLowerCase(),
        );
        return byArtist != 0 ? byArtist : byTitle(a, b);
      });
    case SongSort.recentlyAdded:
      final epoch = DateTime.fromMillisecondsSinceEpoch(0);
      result.sort((a, b) {
        final byDate = (b.addedAt ?? epoch).compareTo(a.addedAt ?? epoch);
        return byDate != 0 ? byDate : byTitle(a, b);
      });
  }
  return result;
}

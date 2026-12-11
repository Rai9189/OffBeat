import 'dart:math';

import '../../models/song.dart';

/// What the library list is ordered by.
enum SongSort {
  title('Title', ('A → Z', 'Z → A')),
  artist('Artist', ('A → Z', 'Z → A')),
  album('Album', ('A → Z', 'Z → A')),
  folder('Folder', ('A → Z', 'Z → A')),
  year('Year', ('Newest', 'Oldest')),
  added('Added time', ('Newest', 'Oldest')),
  duration('Duration', ('Shortest', 'Longest')),
  size('Size', ('Smallest', 'Largest')),
  playCount('Play count', ('Most', 'Least')),
  random('Random', null);

  const SongSort(this.label, this.directions);

  final String label;

  /// Labels for the normal and the reversed order; null when there is no
  /// direction (random).
  final (String, String)? directions;

  /// Ordered by text, so songs can be grouped by their first letter.
  bool get isText =>
      this == title || this == artist || this == album || this == folder;
}

/// How the library is sorted. Saved in the settings.
class SortOptions {
  const SortOptions({
    this.by = SongSort.title,
    this.reversed = false,
    this.symbolsLast = false,
    this.seed = 0,
  });

  final SongSort by;

  /// The second direction of [SongSort.directions], e.g. Z → A.
  final bool reversed;

  /// Titles starting with a symbol go to the # group; otherwise leading
  /// symbols are skipped, so `"Fight"` sorts under F. Numbers and other
  /// scripts are always in the # group, at the end.
  final bool symbolsLast;

  /// Picks the order for [SongSort.random]; a new seed shuffles again.
  final int seed;

  SortOptions copyWith({
    SongSort? by,
    bool? reversed,
    bool? symbolsLast,
    int? seed,
  }) => SortOptions(
    by: by ?? this.by,
    reversed: reversed ?? this.reversed,
    symbolsLast: symbolsLast ?? this.symbolsLast,
    seed: seed ?? this.seed,
  );

  Map<String, Object> toJson() => {
    'by': by.name,
    'reversed': reversed,
    'symbolsLast': symbolsLast,
  };

  factory SortOptions.fromJson(Map<String, dynamic> json) => SortOptions(
    by: SongSort.values.asNameMap()[json['by']] ?? SongSort.title,
    reversed: json['reversed'] == true,
    symbolsLast: json['symbolsLast'] == true,
    seed: Random().nextInt(1 << 31),
  );
}

final _leadingSymbols = RegExp(r'^[^\p{L}\p{N}]+', unicode: true);

/// Songs whose title, version or artist contains [query] (case-insensitive),
/// in the order given by [options].
List<Song> filterAndSortSongs(
  List<Song> songs,
  String query,
  SortOptions options,
) {
  // The whole list is sorted once and kept; typing in the search box then
  // only filters it, which stays fast with thousands of songs.
  final last = _last;
  final sorted =
      last != null &&
          identical(last.songs, songs) &&
          last.options.by == options.by &&
          last.options.reversed == options.reversed &&
          last.options.symbolsLast == options.symbolsLast &&
          last.options.seed == options.seed
      ? last.sorted
      : _sort(songs, options);
  _last = (songs: songs, options: options, sorted: sorted);

  // Accents don't matter either way: "beyonce" finds "Beyoncé".
  final needle = _foldAccents(query.trim().toLowerCase());
  return [
    for (final song in sorted)
      if (needle.isEmpty || _searchKey(song).contains(needle)) song,
  ];
}

({List<Song> songs, SortOptions options, List<Song> sorted})? _last;

List<Song> _sort(List<Song> songs, SortOptions options) {
  final result = [...songs];
  if (options.by == SongSort.random) {
    // Same songs and seed, same order: it only changes on Shuffle again.
    result
      ..sort((a, b) => a.path.compareTo(b.path))
      ..shuffle(Random(options.seed));
    return result;
  }

  final symbolsLast = options.symbolsLast;
  // Each text is folded once and kept, not once per comparison and per
  // keystroke: with thousands of songs that is most of the work.
  final keys = symbolsLast ? _keysSymbolsLast : _keys;
  String key(String text) => keys[text] ??= _textKey(text, symbolsLast);
  int text(String a, String b) => key(a).compareTo(key(b));
  int byTitle(Song a, Song b) => text(a.title, b.title);
  // The # group, then songs missing the value, stay at the end in either
  // direction.
  int lastGroup(String? value) =>
      value == null ? 2 : (_groupOf(key(value)) == '#' ? 1 : 0);

  final sign = options.reversed ? -1 : 1;
  int compareText(String? Function(Song) value, Song a, Song b) {
    final va = value(a), vb = value(b);
    final byGroup = lastGroup(va).compareTo(lastGroup(vb));
    if (byGroup != 0) return byGroup;
    final byValue = va == null || vb == null ? 0 : sign * text(va, vb);
    return byValue != 0 ? byValue : byTitle(a, b);
  }

  // Lowest first, or highest first with [high]; songs without the value
  // stay at the end.
  int compareNumber(
    int? Function(Song) value,
    Song a,
    Song b, {
    bool high = false,
  }) {
    final va = value(a), vb = value(b);
    if (va == null || vb == null) {
      final byMissing = (va == null ? 1 : 0).compareTo(vb == null ? 1 : 0);
      return byMissing != 0 ? byMissing : byTitle(a, b);
    }
    final byValue = (high ? -sign : sign) * va.compareTo(vb);
    return byValue != 0 ? byValue : byTitle(a, b);
  }

  final epoch = DateTime.fromMillisecondsSinceEpoch(0);
  result.sort(switch (options.by) {
    SongSort.title => (a, b) => compareText((s) => s.title, a, b),
    SongSort.artist => (a, b) => compareText((s) => s.artist, a, b),
    SongSort.album => (a, b) => compareText((s) => s.album, a, b),
    SongSort.folder => (a, b) => compareText((s) => s.folderName, a, b),
    // Newest first unless reversed.
    SongSort.added => (a, b) {
      final byDate = sign * (b.addedAt ?? epoch).compareTo(a.addedAt ?? epoch);
      return byDate != 0 ? byDate : byTitle(a, b);
    },
    SongSort.duration => (a, b) {
      final byLength =
          sign *
          (a.duration ?? Duration.zero).compareTo(b.duration ?? Duration.zero);
      return byLength != 0 ? byLength : byTitle(a, b);
    },
    SongSort.year => (a, b) => compareNumber((s) => s.year, a, b, high: true),
    SongSort.size => (a, b) => compareNumber((s) => s.size, a, b),
    SongSort.playCount => (a, b) => compareNumber(
      (s) => s.playCount,
      a,
      b,
      high: true,
    ),
    SongSort.random => throw StateError('handled above'),
  });
  return result;
}

/// The strip letter [song] is listed under with [options], or null when
/// the list isn't ordered by text.
String? sortLetter(Song song, SortOptions options) {
  String group(String text) =>
      letterGroup(text, symbolsLast: options.symbolsLast);
  return switch (options.by) {
    SongSort.title => group(song.title),
    SongSort.artist => group(song.artist),
    SongSort.album => song.album == null ? '#' : group(song.album!),
    SongSort.folder => group(song.folderName),
    _ => null,
  };
}

/// The A–Z letter [text] sorts under, or `#` for numbers, other scripts
/// and (with [symbolsLast]) leading symbols.
String letterGroup(String text, {required bool symbolsLast}) =>
    _groupOf(_textKey(text, symbolsLast));

String _groupOf(String key) {
  final first = key.isEmpty ? 0 : key.codeUnitAt(0);
  return first >= 0x61 && first <= 0x7A ? String.fromCharCode(first - 32) : '#';
}

// Folded sort keys by text. They grow with the library (a few thousand short
// strings), so they are simply kept for the session.
final _keys = <String, String>{};
final _keysSymbolsLast = <String, String>{};

/// What search looks in, folded once per song: title, version and artist,
/// a line each so a word can't run from one into the next.
final _searchKeys = Expando<String>();
String _searchKey(Song song) => _searchKeys[song] ??= _foldAccents(
  // The artist line holds who sings along too, so "Pitbull" finds the song.
  '${song.title}\n${song.version ?? ''}\n${song.artistLine}\n'
          '${song.album ?? ''}'
      .toLowerCase(),
);

/// Whether [text] contains [query], ignoring case and accents, the same way
/// songs are searched.
/// Where [query] shows up in [text], ignoring case and accents as the
/// search does: start and end of each match. Empty when it doesn't, or
/// when lowercasing changed the text's length (a few letters like `İ` do),
/// as the positions would no longer line up with [text].
List<(int, int)> searchMatches(String text, String query) {
  final needle = _foldAccents(query.trim().toLowerCase());
  if (needle.isEmpty) return const [];
  final lower = text.toLowerCase();
  if (lower.length != text.length) return const [];
  final haystack = _foldAccents(lower);
  return [
    for (
      var at = haystack.indexOf(needle);
      at >= 0;
      at = haystack.indexOf(needle, at + needle.length)
    )
      (at, at + needle.length),
  ];
}

bool matchesSearch(String text, String query) =>
    _foldAccents(text.toLowerCase())
        .contains(_foldAccents(query.trim().toLowerCase()));

/// Lowercase text without accents to compare; leading symbols are skipped
/// unless they put the song in the # group.
String _textKey(String text, bool symbolsLast) {
  final key = _foldAccents(text.toLowerCase());
  return symbolsLast ? key : key.replaceFirst(_leadingSymbols, '');
}

/// Accented Latin letters by their plain letter, so `É` sorts with `E`.
const _accents = {
  'a': 'àáâãäåāăąǎæ',
  'c': 'çćĉċč',
  'd': 'ďđ',
  'e': 'èéêëēĕėęě',
  'g': 'ĝğġģ',
  'h': 'ĥħ',
  'i': 'ìíîïĩīĭįı',
  'j': 'ĵ',
  'k': 'ķ',
  'l': 'ĺļľŀł',
  'n': 'ñńņňŉ',
  'o': 'òóôõöøōŏőơœ',
  'r': 'ŕŗř',
  's': 'śŝşšß',
  't': 'ţťŧ',
  'u': 'ùúûüũūŭůűųư',
  'w': 'ŵ',
  'y': 'ýÿŷ',
  'z': 'źżž',
};

final _plainLetter = {
  for (final MapEntry(key: plain, value: accented) in _accents.entries)
    for (final unit in accented.codeUnits) unit: plain.codeUnitAt(0),
};

String _foldAccents(String text) => String.fromCharCodes([
  for (final unit in text.codeUnits)
    _plainLetter[unit] ?? _vietnamese(unit) ?? unit,
]);

/// Vietnamese letters with two marks (U+1EA0–U+1EF9, e.g. `ế`, `ở`).
int? _vietnamese(int unit) => switch (unit) {
  >= 0x1EA0 && <= 0x1EB7 => 0x61, // a
  >= 0x1EB8 && <= 0x1EC7 => 0x65, // e
  >= 0x1EC8 && <= 0x1ECB => 0x69, // i
  >= 0x1ECC && <= 0x1EE3 => 0x6F, // o
  >= 0x1EE4 && <= 0x1EF1 => 0x75, // u
  >= 0x1EF2 && <= 0x1EF9 => 0x79, // y
  _ => null,
};

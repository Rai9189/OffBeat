import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/core/utils/song_filter.dart';
import 'package:offbeat/models/song.dart';

void main() {
  final songs = [
    Song(
      path: '/b',
      title: 'Bohemian Rhapsody',
      artist: 'Queen',
      addedAt: DateTime(2026, 1, 1),
    ),
    Song(
      path: '/a',
      title: 'another one',
      artist: 'Queen',
      addedAt: DateTime(2026, 3, 1),
    ),
    Song(
      path: '/c',
      title: 'Clocks',
      artist: 'Coldplay',
      addedAt: DateTime(2026, 2, 1),
    ),
  ];

  List<String> titles(List<Song> list) => [for (final s in list) s.title];

  test('sorts by title, ignoring case', () {
    expect(
      titles(
        filterAndSortSongs(songs, '', const SortOptions(by: SongSort.title)),
      ),
      ['another one', 'Bohemian Rhapsody', 'Clocks'],
    );
  });

  test('sorts by artist, then title', () {
    expect(
      titles(
        filterAndSortSongs(songs, '', const SortOptions(by: SongSort.artist)),
      ),
      ['Clocks', 'another one', 'Bohemian Rhapsody'],
    );
  });

  test('sorts newest first for added time', () {
    expect(
      titles(
        filterAndSortSongs(songs, '', const SortOptions(by: SongSort.added)),
      ),
      ['another one', 'Clocks', 'Bohemian Rhapsody'],
    );
  });

  test('search ignores accents both ways', () {
    const song = Song(path: '/b', title: 'Halo', artist: 'Beyoncé');
    const sort = SortOptions(by: SongSort.title);
    expect(filterAndSortSongs([song], 'beyonce', sort), [song]);
    expect(filterAndSortSongs([song], 'BEYONCÉ', sort), [song]);
    expect(filterAndSortSongs([song], 'beyonx', sort), isEmpty);
  });

  test('searches the version too', () {
    const remix = Song(path: '/r', title: 'Clocks', version: 'Remix');
    expect(
      filterAndSortSongs(
        [...songs, remix],
        'remix',
        const SortOptions(by: SongSort.title),
      ),
      [remix],
    );
  });

  test('searches title and artist, ignoring case and spaces', () {
    expect(
      titles(
        filterAndSortSongs(
          songs,
          '  QUEEN ',
          const SortOptions(by: SongSort.title),
        ),
      ),
      ['another one', 'Bohemian Rhapsody'],
    );
    expect(
      titles(
        filterAndSortSongs(songs, 'clo', const SortOptions(by: SongSort.title)),
      ),
      ['Clocks'],
    );
    expect(
      filterAndSortSongs(
        songs,
        'nothing',
        const SortOptions(by: SongSort.title),
      ),
      isEmpty,
    );
  });

  group('more sorts', () {
    final mixed = [
      Song(
        path: '/x/1',
        title: '"Fight To Survive."',
        artist: 'B',
        album: 'Zeta',
        duration: const Duration(minutes: 3),
      ),
      Song(
        path: '/y/2',
        title: 'Echo',
        artist: 'A',
        duration: const Duration(minutes: 5),
      ),
      Song(
        path: '/z/3',
        title: '99 Problems',
        artist: 'C',
        album: 'Alpha',
        duration: const Duration(minutes: 1),
      ),
      Song(path: '/w/4', title: 'apple', artist: 'D', album: 'Alpha'),
    ];
    List<String> sorted(SortOptions options) =>
        titles(filterAndSortSongs(mixed, '', options));

    test('skips leading symbols, or puts them under #', () {
      // Numbers are always under #, at the end.
      expect(sorted(const SortOptions()), [
        'apple',
        'Echo',
        '"Fight To Survive."',
        '99 Problems',
      ]);
      expect(sorted(const SortOptions(symbolsLast: true)), [
        'apple',
        'Echo',
        '"Fight To Survive."',
        '99 Problems',
      ]);
      // Reversing keeps the # group at the end, reversed inside too.
      expect(sorted(const SortOptions(symbolsLast: true, reversed: true)), [
        'Echo',
        'apple',
        '99 Problems',
        '"Fight To Survive."',
      ]);
    });

    test('songs without an album stay last either way', () {
      expect(sorted(const SortOptions(by: SongSort.album)), [
        '99 Problems',
        'apple',
        '"Fight To Survive."',
        'Echo',
      ]);
      expect(sorted(const SortOptions(by: SongSort.album, reversed: true)), [
        '"Fight To Survive."',
        '99 Problems',
        'apple',
        'Echo',
      ]);
    });

    test('sorts by duration and folder', () {
      expect(sorted(const SortOptions(by: SongSort.duration)).first, 'apple');
      expect(
        sorted(const SortOptions(by: SongSort.duration, reversed: true)).first,
        'Echo',
      );
      expect(sorted(const SortOptions(by: SongSort.folder)), [
        'apple',
        '"Fight To Survive."',
        'Echo',
        '99 Problems',
      ]);
    });

    test('random keeps its order until the seed changes', () {
      const options = SortOptions(by: SongSort.random, seed: 7);
      expect(sorted(options), sorted(options));
      expect(sorted(options).toSet(), {for (final song in mixed) song.title});
    });
  });

  test('groups by A–Z, ignoring accents; other scripts go under #', () {
    String group(String title, {bool symbolsLast = false}) =>
        letterGroup(title, symbolsLast: symbolsLast);

    expect(group('Édith'), 'E');
    expect(group('Ước Gì'), 'U');
    expect(group('"Fight"'), 'F');
    expect(group('"Fight"', symbolsLast: true), '#');
    expect(group('99 Problems'), '#');
    expect(group('千本桜'), '#');
    expect(group('Любовь'), '#');

    final songs = [
      for (final title in ['千本桜', 'Zebra', 'Édith', 'apple'])
        Song(path: '/$title', title: title, artist: 'A'),
    ];
    expect(titles(filterAndSortSongs(songs, '', const SortOptions())), [
      'apple',
      'Édith',
      'Zebra',
      '千本桜',
    ]);
  });

  test('sorts by year, size and play count; missing values last', () {
    final songs = [
      const Song(path: '/1', title: 'Old', year: 1975, size: 300, playCount: 2),
      const Song(path: '/2', title: 'New', year: 2024, size: 100, playCount: 9),
      const Song(path: '/3', title: 'Unknown', size: 200),
    ];
    List<String> sorted(SongSort by, {bool reversed = false}) => titles(
      filterAndSortSongs(songs, '', SortOptions(by: by, reversed: reversed)),
    );

    expect(sorted(SongSort.year), ['New', 'Old', 'Unknown']);
    expect(sorted(SongSort.year, reversed: true), ['Old', 'New', 'Unknown']);
    expect(sorted(SongSort.size), ['New', 'Unknown', 'Old']);
    expect(sorted(SongSort.playCount), ['New', 'Old', 'Unknown']);
  });

  test('searchMatches finds every match, ignoring case and accents', () {
    expect(searchMatches('Tulus', 'tul'), [(0, 3)]);
    expect(searchMatches('Beyoncé', 'yonce'), [(2, 7)]);
    expect(searchMatches('la la land', 'la'), [(0, 2), (3, 5), (6, 8)]);
    expect(searchMatches('Gajah', 'tulus'), isEmpty);
    expect(searchMatches('Gajah', '  '), isEmpty);
  });
}

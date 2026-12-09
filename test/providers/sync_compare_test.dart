import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/models/song.dart';
import 'package:offbeat/providers/sync_provider.dart';
import 'package:offbeat/services/sync.dart';

void main() {
  final monday = DateTime(2026, 12, 7);
  final tuesday = DateTime(2026, 12, 8);

  ({Song song, int size, DateTime modified}) mine(
    String path, {
    int size = 100,
    DateTime? modified,
  }) => (song: Song.fromPath(path), size: size, modified: modified ?? monday);

  RemoteSong theirs(
    int index,
    String file, {
    int size = 100,
    DateTime? modified,
    String? title,
  }) => (
    index: index,
    file: file,
    title: title ?? file.split('.').first,
    artist: Song.unknownArtist,
    size: size,
    modified: modified ?? monday,
  );

  test('songs only one side has', () {
    final result = compareLibraries(
      [mine('/m/Both.mp3'), mine('/m/Mine.mp3')],
      [theirs(0, 'Both.mp3'), theirs(1, 'Theirs.mp3')],
    );
    expect(result.onlyHere.map((s) => s.path), ['/m/Mine.mp3']);
    expect(result.onlyThere.map((s) => s.file), ['Theirs.mp3']);
    expect(result.changed, isEmpty);
  });

  test('the same file with another size differs, newer side wins', () {
    final result = compareLibraries(
      [
        mine('/m/Edited there.mp3', modified: monday),
        mine('/m/Edited here.mp3', size: 120, modified: tuesday),
      ],
      [
        theirs(0, 'Edited there.mp3', size: 130, modified: tuesday),
        theirs(1, 'Edited here.mp3', modified: monday),
      ],
    );
    expect(result.onlyHere, isEmpty);
    expect(result.onlyThere, isEmpty);
    expect(
      {for (final c in result.changed) c.theirs.file: c.theirsNewer},
      {'Edited there.mp3': true, 'Edited here.mp3': false},
    );
  });

  test('a missing file on the other side (size 0) is not a change', () {
    final result = compareLibraries(
      [mine('/m/Gone.mp3')],
      [theirs(0, 'Gone.mp3', size: 0)],
    );
    expect(result.changed, isEmpty);
  });
}

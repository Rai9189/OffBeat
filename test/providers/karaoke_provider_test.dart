import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/models/song.dart';
import 'package:offbeat/providers/karaoke_provider.dart';

Song song(String name) => Song(path: '$name.mp3', title: name);

void main() {
  final queue = [song('a'), song('b'), song('c')];

  test('karaoke goes on the current song and the next', () {
    expect(karaokeSongs(queue, 0), [queue[0], queue[1]]);
    expect(karaokeSongs(queue, 1), [queue[1], queue[2]]);
  });

  test('the last song has no next', () {
    expect(karaokeSongs(queue, 2), [queue[2]]);
  });

  test('nothing without a current song', () {
    expect(karaokeSongs(queue, null), isEmpty);
    expect(karaokeSongs(const [], 0), isEmpty);
    expect(karaokeSongs(queue, 3), isEmpty);
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/core/utils/play_counter.dart';

void main() {
  /// Plays from [from] to [to] in steps of 200 ms; returns how often it
  /// counted.
  int play(PlayCounter counter, int fromMs, int toMs, {Duration? length}) {
    var counts = 0;
    for (var ms = fromMs; ms <= toMs; ms += 200) {
      if (counter.update(Duration(milliseconds: ms), length)) counts++;
    }
    return counts;
  }

  const song = Duration(minutes: 4);

  test('counts once after 30 seconds of listening', () {
    final counter = PlayCounter();
    expect(play(counter, 0, 29800, length: song), 0);
    expect(play(counter, 30000, 120000, length: song), 1);
  });

  test('a skip after a few seconds does not count', () {
    final counter = PlayCounter();
    expect(play(counter, 0, 5000, length: song), 0);
    counter.reset(); // next song
    expect(play(counter, 0, 3000, length: song), 0);
  });

  test('seeking forward is not listening', () {
    final counter = PlayCounter();
    expect(play(counter, 0, 10000, length: song), 0);
    expect(play(counter, 100000, 115000, length: song), 0); // 25 s heard
    expect(play(counter, 115200, 120000, length: song), 1);
  });

  test('a song shorter than 30 seconds counts at its end', () {
    final counter = PlayCounter();
    const short = Duration(seconds: 20);
    expect(play(counter, 0, 15000, length: short), 0);
    expect(play(counter, 15200, 20000, length: short), 1);
  });

  test('repeat one counts every time round', () {
    final counter = PlayCounter();
    expect(play(counter, 0, 40000, length: song), 1);
    expect(play(counter, 0, 40000, length: song), 1);
  });

  test('a very short song on repeat counts once each 30 s, not each round', () {
    final counter = PlayCounter();
    const blip = Duration(milliseconds: 1800);
    var plays = 0;
    for (var round = 0; round < 40; round++) {
      plays += play(counter, 0, 1800, length: blip); // 72 s in all
    }
    expect(plays, 3);
  });
}

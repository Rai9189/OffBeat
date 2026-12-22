import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/services/power.dart';

void main() {
  test('music keeps the laptop awake; the screen only on a watched page', () {
    expect(keepAwakeFor(playing: true, downloading: false, watching: true), (
      system: true,
      display: true,
    ));
    expect(keepAwakeFor(playing: true, downloading: false, watching: false), (
      system: true,
      display: false,
    ));
  });

  test('a download keeps it awake, the screen may turn off', () {
    expect(keepAwakeFor(playing: false, downloading: true, watching: true), (
      system: true,
      display: false,
    ));
  });

  test('paused, the laptop sleeps as usual', () {
    expect(keepAwakeFor(playing: false, downloading: false, watching: true), (
      system: false,
      display: false,
    ));
  });

  test('stopped a moment ago, the screen stays on a watched page', () {
    expect(
      keepAwakeFor(
        playing: false,
        downloading: false,
        watching: true,
        playedLately: true,
      ),
      (system: false, display: true),
    );
    expect(
      keepAwakeFor(
        playing: false,
        downloading: false,
        watching: false,
        playedLately: true,
      ),
      (system: false, display: false),
    );
  });
}

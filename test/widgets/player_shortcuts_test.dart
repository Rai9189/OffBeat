import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/widgets/player_shortcuts.dart';

void main() {
  KeyDownEvent down(LogicalKeyboardKey key) => KeyDownEvent(
    physicalKey: PhysicalKeyboardKey.keyA,
    logicalKey: key,
    timeStamp: Duration.zero,
  );

  KeyRepeatEvent repeat(LogicalKeyboardKey key) => KeyRepeatEvent(
    physicalKey: PhysicalKeyboardKey.keyA,
    logicalKey: key,
    timeStamp: Duration.zero,
  );

  PlayerShortcut? map(
    KeyEvent event, {
    bool ctrl = false,
    bool typing = false,
  }) => shortcutFor(event, ctrl: ctrl, typing: typing);

  test('space plays or pauses', () {
    expect(map(down(LogicalKeyboardKey.space)), PlayerShortcut.playPause);
  });

  test('arrows seek, and Ctrl+arrows change song', () {
    expect(
      map(down(LogicalKeyboardKey.arrowRight)),
      PlayerShortcut.seekForward,
    );
    expect(
      map(down(LogicalKeyboardKey.arrowLeft)),
      PlayerShortcut.seekBackward,
    );
    expect(
      map(down(LogicalKeyboardKey.arrowRight), ctrl: true),
      PlayerShortcut.next,
    );
    expect(
      map(down(LogicalKeyboardKey.arrowLeft), ctrl: true),
      PlayerShortcut.previous,
    );
  });

  test('holding an arrow keeps seeking but does not skip songs', () {
    expect(
      map(repeat(LogicalKeyboardKey.arrowRight)),
      PlayerShortcut.seekForward,
    );
    expect(map(repeat(LogicalKeyboardKey.arrowRight), ctrl: true), isNull);
    expect(map(repeat(LogicalKeyboardKey.space)), isNull);
  });

  test('Ctrl+F opens search', () {
    expect(
      map(down(LogicalKeyboardKey.keyF), ctrl: true),
      PlayerShortcut.search,
    );
    expect(map(down(LogicalKeyboardKey.keyF)), isNull);
  });

  test('typing in a text field only keeps media keys', () {
    expect(map(down(LogicalKeyboardKey.space), typing: true), isNull);
    expect(map(down(LogicalKeyboardKey.arrowLeft), typing: true), isNull);
    expect(
      map(down(LogicalKeyboardKey.mediaPlayPause), typing: true),
      PlayerShortcut.playPause,
    );
    expect(
      map(down(LogicalKeyboardKey.mediaTrackNext), typing: true),
      PlayerShortcut.next,
    );
  });

  test('key releases and other keys are ignored', () {
    expect(
      shortcutFor(
        const KeyUpEvent(
          physicalKey: PhysicalKeyboardKey.space,
          logicalKey: LogicalKeyboardKey.space,
          timeStamp: Duration.zero,
        ),
        ctrl: false,
        typing: false,
      ),
      isNull,
    );
    expect(map(down(LogicalKeyboardKey.keyQ)), isNull);
  });
}

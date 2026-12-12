import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/widgets/player_shortcuts.dart';
import 'package:offbeat/widgets/shortcuts_sheet.dart';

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

  test('letters follow YouTube', () {
    expect(map(down(LogicalKeyboardKey.keyK)), PlayerShortcut.playPause);
    expect(map(down(LogicalKeyboardKey.keyL)), PlayerShortcut.jumpForward);
    expect(map(down(LogicalKeyboardKey.keyJ)), PlayerShortcut.jumpBackward);
    expect(map(repeat(LogicalKeyboardKey.keyL)), PlayerShortcut.jumpForward);
    expect(map(down(LogicalKeyboardKey.keyM)), PlayerShortcut.mute);
    expect(map(down(LogicalKeyboardKey.keyC)), PlayerShortcut.lyrics);
    expect(map(down(LogicalKeyboardKey.keyF)), PlayerShortcut.nowPlaying);
    expect(map(down(LogicalKeyboardKey.keyQ)), PlayerShortcut.queue);
    expect(map(down(LogicalKeyboardKey.keyS)), PlayerShortcut.shuffle);
    expect(map(down(LogicalKeyboardKey.keyR)), PlayerShortcut.repeat);
    expect(
      shortcutFor(
        down(LogicalKeyboardKey.keyN),
        ctrl: false,
        typing: false,
        shift: true,
      ),
      PlayerShortcut.next,
    );
    expect(
      shortcutFor(
        down(LogicalKeyboardKey.keyP),
        ctrl: false,
        typing: false,
        shift: true,
      ),
      PlayerShortcut.previous,
    );
    expect(map(down(LogicalKeyboardKey.digit5)), PlayerShortcut.seekToPart);
    expect(digitOf(LogicalKeyboardKey.numpad7), 7);
    expect(
      map(down(LogicalKeyboardKey.keyD), ctrl: true),
      PlayerShortcut.favorite,
    );
    // Letters are text while typing, and Ctrl+letters are left alone.
    expect(map(down(LogicalKeyboardKey.keyM), typing: true), isNull);
    expect(map(down(LogicalKeyboardKey.keyM), ctrl: true), isNull);
    expect(map(repeat(LogicalKeyboardKey.keyS)), isNull);
  });

  test('? lists the shortcuts', () {
    final question = KeyDownEvent(
      physicalKey: PhysicalKeyboardKey.slash,
      logicalKey: LogicalKeyboardKey.slash,
      character: '?',
      timeStamp: Duration.zero,
    );
    expect(map(question), PlayerShortcut.help);
  });

  test('Ctrl+F opens search', () {
    expect(
      map(down(LogicalKeyboardKey.keyF), ctrl: true),
      PlayerShortcut.search,
    );
    expect(map(down(LogicalKeyboardKey.keyF)), PlayerShortcut.nowPlaying);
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

  test('up and down set the volume, also held, but not while typing', () {
    expect(map(down(LogicalKeyboardKey.arrowUp)), PlayerShortcut.volumeUp);
    expect(
      map(repeat(LogicalKeyboardKey.arrowDown)),
      PlayerShortcut.volumeDown,
    );
    expect(map(down(LogicalKeyboardKey.arrowUp), typing: true), isNull);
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
    expect(map(down(LogicalKeyboardKey.keyZ)), isNull);
  });

  test('Esc closes, also while typing, but not when held', () {
    expect(map(down(LogicalKeyboardKey.escape)), PlayerShortcut.close);
    expect(
      map(down(LogicalKeyboardKey.escape), typing: true),
      PlayerShortcut.close,
    );
    expect(map(repeat(LogicalKeyboardKey.escape)), isNull);
  });

  testWidgets('Esc closes the top screen, never the home page', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          navigatorKey: rootNavigatorKey,
          builder: (context, child) => PlayerShortcuts(child: child!),
          home: const Text('home'),
        ),
      ),
    );
    rootNavigatorKey.currentState!.push(
      MaterialPageRoute<void>(builder: (_) => const Text('player')),
    );
    await tester.pumpAndSettle();
    expect(find.text('player'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('player'), findsNothing);
    expect(find.text('home'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('home'), findsOneWidget);
  });

  testWidgets('? opens the shortcut list once; ? again closes it', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          navigatorKey: rootNavigatorKey,
          builder: (context, child) => PlayerShortcuts(child: child!),
          home: const Text('home'),
        ),
      ),
    );
    Future<void> question() async {
      await tester.sendKeyEvent(LogicalKeyboardKey.slash, character: '?');
      await tester.pumpAndSettle();
    }

    await question();
    expect(find.byType(ShortcutsSheet), findsOneWidget);
    await question();
    expect(find.byType(ShortcutsSheet), findsNothing);
    await question();
    expect(find.byType(ShortcutsSheet), findsOneWidget);
  });

  testWidgets('Esc closes a page beside the sidebar; typing leaves the field '
      'first', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          navigatorKey: rootNavigatorKey,
          builder: (context, child) => PlayerShortcuts(child: child!),
          home: Navigator(
            key: pagesNavigatorKey,
            onGenerateRoute: (_) =>
                MaterialPageRoute<void>(builder: (_) => const Text('tab')),
          ),
        ),
      ),
    );
    pagesNavigatorKey.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => const Material(child: TextField(key: Key('field'))),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('field')));
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('field')), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('field')), findsNothing);
    expect(find.text('tab'), findsOneWidget);
  });
}

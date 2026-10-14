import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/library_provider.dart';
import '../providers/player_provider.dart';

enum PlayerShortcut {
  playPause,
  seekForward,
  seekBackward,
  next,
  previous,
  search,
}

/// How far ← and → jump.
const seekStep = Duration(seconds: 5);

/// Maps a key press to a player action, or null when it is not a shortcut.
///
/// - Space: play/pause
/// - ← / →: seek 5 seconds
/// - Ctrl+← / Ctrl+→: previous / next song
/// - Ctrl+F: search
/// - Keyboard media keys always work, even while typing.
///
/// While a text field has focus ([typing]) only media keys count, so Space
/// and the arrows keep working for text.
PlayerShortcut? shortcutFor(
  KeyEvent event, {
  required bool ctrl,
  required bool typing,
}) {
  if (event is KeyUpEvent) return null;
  final key = event.logicalKey;
  final isRepeat = event is KeyRepeatEvent;

  if (!isRepeat) {
    if (key == LogicalKeyboardKey.mediaPlayPause ||
        key == LogicalKeyboardKey.mediaPlay ||
        key == LogicalKeyboardKey.mediaPause) {
      return PlayerShortcut.playPause;
    }
    if (key == LogicalKeyboardKey.mediaTrackNext) return PlayerShortcut.next;
    if (key == LogicalKeyboardKey.mediaTrackPrevious) {
      return PlayerShortcut.previous;
    }
  }
  if (typing) return null;

  if (key == LogicalKeyboardKey.arrowRight) {
    if (ctrl) return isRepeat ? null : PlayerShortcut.next;
    return PlayerShortcut.seekForward;
  }
  if (key == LogicalKeyboardKey.arrowLeft) {
    if (ctrl) return isRepeat ? null : PlayerShortcut.previous;
    return PlayerShortcut.seekBackward;
  }
  if (isRepeat) return null;
  if (key == LogicalKeyboardKey.space && !ctrl) return PlayerShortcut.playPause;
  if (key == LogicalKeyboardKey.keyF && ctrl) return PlayerShortcut.search;
  return null;
}

/// Handles the keyboard shortcuts for the whole app.
class PlayerShortcuts extends ConsumerWidget {
  const PlayerShortcuts({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Focus(
      autofocus: true,
      onKeyEvent: (node, event) {
        final keyboard = HardwareKeyboard.instance;
        final shortcut = shortcutFor(
          event,
          ctrl: keyboard.isControlPressed || keyboard.isMetaPressed,
          typing: _isTyping(),
        );
        if (shortcut == null) return KeyEventResult.ignored;
        _run(ref, shortcut);
        return KeyEventResult.handled;
      },
      child: child,
    );
  }

  static bool _isTyping() {
    final focused = FocusManager.instance.primaryFocus?.context;
    return focused?.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  static void _run(WidgetRef ref, PlayerShortcut shortcut) {
    if (shortcut == PlayerShortcut.search) {
      ref.read(searchRequestProvider.notifier).request();
      return;
    }

    final handler = ref.read(audioHandlerProvider);
    if (handler.currentSong == null) return;
    switch (shortcut) {
      case PlayerShortcut.playPause:
        handler.playing ? handler.pause() : handler.play();
      case PlayerShortcut.seekForward:
        final target = handler.position + seekStep;
        final duration = handler.duration;
        handler.seek(duration != null && target > duration ? duration : target);
      case PlayerShortcut.seekBackward:
        final target = handler.position - seekStep;
        handler.seek(target.isNegative ? Duration.zero : target);
      case PlayerShortcut.next:
        handler.skipToNext();
      case PlayerShortcut.previous:
        handler.skipToPrevious();
      case PlayerShortcut.search:
        break;
    }
  }
}

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/layout.dart';
import '../providers/layout_provider.dart';
import '../providers/library_provider.dart';
import '../providers/player_provider.dart';
import '../screens/now_playing_screen.dart';
import '../providers/database_provider.dart';
import 'glass.dart';
import 'shortcuts_sheet.dart';
import 'volume_control.dart';

enum PlayerShortcut {
  playPause,
  seekForward,
  seekBackward,

  /// J / L: back or ahead 10 seconds, as on YouTube.
  jumpForward,
  jumpBackward,

  /// 0–9: to that tenth of the song.
  seekToPart,
  next,
  previous,
  volumeUp,
  volumeDown,
  search,
  mute,
  lyrics,
  queue,
  shuffle,
  repeat,
  favorite,
  nowPlaying,
  help,

  /// Esc: closes the screen, menu or sheet on top.
  close,
}

/// The app's root navigator, where full screens, menus and sheets open, so
/// Esc can close the one on top.
final rootNavigatorKey = GlobalKey<NavigatorState>();

/// Where pages opened from a tab sit in the laptop layout (beside the
/// sidebar), so Esc can close those too.
final pagesNavigatorKey = GlobalKey<NavigatorState>();

/// [label] with its key in brackets for a tooltip, on the laptop only:
/// phones have no keyboard.
String withShortcut(String label, String key) =>
    Platform.isAndroid ? label : '$label ($key)';

/// How far ← and → jump.
const seekStep = Duration(seconds: 5);

/// How far J and L jump.
const jumpStep = Duration(seconds: 10);

const _digits = [
  LogicalKeyboardKey.digit0,
  LogicalKeyboardKey.digit1,
  LogicalKeyboardKey.digit2,
  LogicalKeyboardKey.digit3,
  LogicalKeyboardKey.digit4,
  LogicalKeyboardKey.digit5,
  LogicalKeyboardKey.digit6,
  LogicalKeyboardKey.digit7,
  LogicalKeyboardKey.digit8,
  LogicalKeyboardKey.digit9,
];
const _numpadDigits = [
  LogicalKeyboardKey.numpad0,
  LogicalKeyboardKey.numpad1,
  LogicalKeyboardKey.numpad2,
  LogicalKeyboardKey.numpad3,
  LogicalKeyboardKey.numpad4,
  LogicalKeyboardKey.numpad5,
  LogicalKeyboardKey.numpad6,
  LogicalKeyboardKey.numpad7,
  LogicalKeyboardKey.numpad8,
  LogicalKeyboardKey.numpad9,
];

/// The digit a key types, or null.
int? digitOf(LogicalKeyboardKey key) {
  final i = _digits.indexOf(key);
  if (i >= 0) return i;
  final n = _numpadDigits.indexOf(key);
  return n >= 0 ? n : null;
}

/// Maps a key press to a player action, or null when it is not a shortcut.
/// The keys follow YouTube's, which many people already know:
///
/// - Space or K: play/pause
/// - ← / →: back / ahead 5 seconds; J / L: 10 seconds
/// - Shift+N / Shift+P (or Ctrl+→ / Ctrl+←): next / previous song
/// - ↑ / ↓: volume (laptop); M: mute
/// - 0–9: to that tenth of the song
/// - F: open or close Now Playing (also Ctrl+Enter); C: lyrics
/// - Q: queue, S: shuffle, R: repeat, Ctrl+D: favorite, Ctrl+F: search
/// - ?: the list of shortcuts
/// - Esc: close what's on top (also while typing)
/// - Keyboard media keys always work, even while typing.
///
/// While a text field has focus ([typing]) only media keys and Esc count,
/// so letters, Space and the arrows keep working for text.
PlayerShortcut? shortcutFor(
  KeyEvent event, {
  required bool ctrl,
  required bool typing,
  bool shift = false,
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
  if (key == LogicalKeyboardKey.escape) {
    return isRepeat ? null : PlayerShortcut.close;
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
  if (key == LogicalKeyboardKey.arrowUp && !ctrl) {
    return PlayerShortcut.volumeUp;
  }
  if (key == LogicalKeyboardKey.arrowDown && !ctrl) {
    return PlayerShortcut.volumeDown;
  }
  if (!ctrl) {
    if (key == LogicalKeyboardKey.keyL) return PlayerShortcut.jumpForward;
    if (key == LogicalKeyboardKey.keyJ) return PlayerShortcut.jumpBackward;
  }
  if (isRepeat) return null;
  if (ctrl) {
    if (key == LogicalKeyboardKey.keyF) return PlayerShortcut.search;
    if (key == LogicalKeyboardKey.keyD) return PlayerShortcut.favorite;
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      return PlayerShortcut.nowPlaying;
    }
    return null;
  }
  if (event.character == '?') return PlayerShortcut.help;
  if (shift) {
    return switch (key) {
      LogicalKeyboardKey.keyN => PlayerShortcut.next,
      LogicalKeyboardKey.keyP => PlayerShortcut.previous,
      _ => null,
    };
  }
  if (digitOf(key) != null) return PlayerShortcut.seekToPart;
  return switch (key) {
    LogicalKeyboardKey.space ||
    LogicalKeyboardKey.keyK => PlayerShortcut.playPause,
    LogicalKeyboardKey.keyM => PlayerShortcut.mute,
    LogicalKeyboardKey.keyC => PlayerShortcut.lyrics,
    LogicalKeyboardKey.keyF => PlayerShortcut.nowPlaying,
    LogicalKeyboardKey.keyQ => PlayerShortcut.queue,
    LogicalKeyboardKey.keyS => PlayerShortcut.shuffle,
    LogicalKeyboardKey.keyR => PlayerShortcut.repeat,
    _ => null,
  };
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
          shift: keyboard.isShiftPressed,
          typing: _isTyping(),
        );
        if (shortcut == null) return KeyEventResult.ignored;
        if (shortcut == PlayerShortcut.close) {
          // First what was opened over the home page.
          final navigator = rootNavigatorKey.currentState;
          if (navigator != null && navigator.canPop()) {
            navigator.maybePop();
            return KeyEventResult.handled;
          }
          // Then, on the laptop, a page opened from a tab (Edit song,
          // an album...). While typing, the first Esc only leaves the
          // field, so a page can't close in the middle of typing.
          final pages = pagesNavigatorKey.currentState;
          if (pages == null || !pages.canPop()) {
            return KeyEventResult.ignored;
          }
          if (_isTyping()) {
            // Focus comes here, not just off the field: dropped focus can
            // land above this widget, and the next Esc would never arrive.
            node.requestFocus();
          } else {
            pages.maybePop();
          }
          return KeyEventResult.handled;
        }
        _run(ref, shortcut, event);
        return KeyEventResult.handled;
      },
      child: child,
    );
  }

  static bool _isTyping() {
    final focused = FocusManager.instance.primaryFocus?.context;
    return focused?.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  /// Whether Now Playing is the screen on top.
  static bool _nowPlayingOnTop(NavigatorState navigator) {
    var onTop = false;
    // Looks at the top route without popping anything.
    navigator.popUntil((route) {
      onTop = route.settings.name == NowPlayingScreen.routeName;
      return true;
    });
    return onTop;
  }

  /// The open shortcut list, if any.
  static BuildContext? _helpContext;

  static void _run(WidgetRef ref, PlayerShortcut shortcut, KeyEvent event) {
    final navigator = rootNavigatorKey.currentState;
    switch (shortcut) {
      case PlayerShortcut.search:
        ref.read(searchRequestProvider.notifier).request();
        return;
      case PlayerShortcut.help:
        // Pressing ? again closes the list instead of stacking another one.
        if (_helpContext case final open? when open.mounted) {
          Navigator.of(open).pop();
        } else if (navigator != null) {
          showGlassSheet<void>(
            context: navigator.context,
            builder: (context) {
              _helpContext = context;
              return const ShortcutsSheet();
            },
          ).whenComplete(() => _helpContext = null);
        }
        return;
      case PlayerShortcut.queue:
        // The laptop's side panel; elsewhere the queue is a sheet.
        if (navigator != null &&
            navigator.context.isWideLayout &&
            !_nowPlayingOnTop(navigator)) {
          ref.read(sidePanelProvider.notifier).toggle(SidePanel.queue);
        }
        return;
      case PlayerShortcut.lyrics:
        if (navigator == null || !navigator.context.isWideLayout) return;
        if (_nowPlayingOnTop(navigator)) {
          ref.read(lyricsBesideProvider.notifier).toggle();
        } else {
          ref.read(sidePanelProvider.notifier).toggle(SidePanel.lyrics);
        }
        return;
      default:
    }

    final handler = ref.read(audioHandlerProvider);
    if (handler.currentSong == null) return;
    void seekBy(Duration step) {
      final target = handler.position + step;
      final duration = handler.duration;
      if (target.isNegative) {
        handler.seek(Duration.zero);
      } else {
        handler.seek(duration != null && target > duration ? duration : target);
      }
    }

    switch (shortcut) {
      case PlayerShortcut.playPause:
        handler.playing ? handler.pause() : handler.play();
      case PlayerShortcut.seekForward:
        seekBy(seekStep);
      case PlayerShortcut.seekBackward:
        seekBy(-seekStep);
      case PlayerShortcut.jumpForward:
        seekBy(jumpStep);
      case PlayerShortcut.jumpBackward:
        seekBy(-jumpStep);
      case PlayerShortcut.seekToPart:
        final digit = digitOf(event.logicalKey);
        final duration = handler.duration;
        if (digit != null && duration != null) {
          handler.seek(duration * (digit / 10));
        }
      case PlayerShortcut.next:
        handler.skipToNext();
      case PlayerShortcut.previous:
        handler.skipToPrevious();
      // Phones have volume keys; the slider is the laptop's.
      case PlayerShortcut.volumeUp when !Platform.isAndroid:
        handler.setVolume(handler.volume + volumeStep);
      case PlayerShortcut.volumeDown when !Platform.isAndroid:
        handler.setVolume(handler.volume - volumeStep);
      case PlayerShortcut.volumeUp || PlayerShortcut.volumeDown:
        break;
      case PlayerShortcut.mute when !Platform.isAndroid:
        toggleMute(handler);
      case PlayerShortcut.shuffle:
        handler.toggleShuffle();
      case PlayerShortcut.repeat:
        handler.cycleRepeatMode();
      case PlayerShortcut.favorite:
        final path = handler.currentSong!.path;
        ref
            .read(songRepositoryProvider)
            .setFavorite(path, !ref.read(isFavoriteProvider(path)));
      case PlayerShortcut.nowPlaying:
        if (navigator == null) break;
        if (_nowPlayingOnTop(navigator)) {
          navigator.pop();
        } else {
          navigator.push(
            NowPlayingScreen.route(wide: navigator.context.isWideLayout),
          );
        }
      case _:
        break;
    }
  }
}

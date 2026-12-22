import 'dart:io';

import 'package:flutter/services.dart';

const _channel = MethodChannel('offbeat/power');

/// What the laptop should stay awake for: [system] keeps it from going to
/// sleep (the music would stop), [display] also keeps the screen on.
typedef KeepAwake = ({bool system, bool display});

/// Music playing keeps the laptop awake, and so does a download; the screen
/// stays on only while a page that is watched (Now Playing, Sync lyrics) is
/// open with music playing, or [playedLately] (stopped a few minutes ago,
/// so there is time to pick the next song). Paused, the laptop sleeps as
/// usual.
KeepAwake keepAwakeFor({
  required bool playing,
  required bool downloading,
  required bool watching,
  bool playedLately = false,
}) => (
  system: playing || downloading,
  display: (playing || playedLately) && watching,
);

/// Tells Windows what to stay awake for (windows/runner/power.cpp). Nothing
/// on Android: a phone keeps playing with its screen off.
Future<void> keepAwake(KeepAwake awake) async {
  if (!Platform.isWindows) return;
  try {
    await _channel.invokeMethod<void>('keepAwake', {
      'system': awake.system,
      'display': awake.display,
    });
  } on MissingPluginException {
    // Tests and builds without the runner's channel.
  }
}

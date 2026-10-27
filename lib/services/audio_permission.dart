import 'dart:io';

import 'package:flutter/services.dart';

/// Talks to MainActivity.kt, which asks Android for permission to read
/// audio files (READ_MEDIA_AUDIO on Android 13+, READ_EXTERNAL_STORAGE
/// before that) and to change them ("All files access"), and opens links.
const _channel = MethodChannel('offbeat/permissions');

/// Asks for permission to read audio files. Windows needs no permission.
Future<bool> requestAudioPermission() async {
  if (!Platform.isAndroid) return true;
  return await _channel.invokeMethod<bool>('requestAudio') ?? false;
}

/// Opens OffBeat's page in the Android settings, so the user can allow a
/// permission they denied before.
Future<void> openPermissionSettings() async {
  if (Platform.isAndroid) await _channel.invokeMethod<void>('openSettings');
}

/// Asks for permission to change and delete music files. On Android 11+
/// this opens the "All files access" switch. Windows needs no permission.
Future<bool> requestWriteAccess() async {
  if (!Platform.isAndroid) return true;
  return await _channel.invokeMethod<bool>('requestWrite') ?? false;
}

/// Opens [url] in the browser.
Future<void> openUrl(String url) async {
  if (Platform.isAndroid) {
    await _channel.invokeMethod<void>('openUrl', {'url': url});
  } else if (Platform.isWindows) {
    await Process.run('rundll32', ['url.dll,FileProtocolHandler', url]);
  }
}

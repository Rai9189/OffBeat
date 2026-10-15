import 'dart:io';

import 'package:flutter/services.dart';

/// Talks to MainActivity.kt, which asks Android for permission to read
/// audio files (READ_MEDIA_AUDIO on Android 13+, READ_EXTERNAL_STORAGE
/// before that).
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

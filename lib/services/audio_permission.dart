import 'dart:io';

import 'package:permission_handler/permission_handler.dart';

/// Asks for permission to read audio files.
///
/// Android 13+ uses READ_MEDIA_AUDIO ([Permission.audio]), older versions use
/// READ_EXTERNAL_STORAGE ([Permission.storage]). We ask for both and accept
/// whichever one the system grants. Windows needs no permission.
Future<bool> requestAudioPermission() async {
  if (!Platform.isAndroid) return true;

  final statuses = await [Permission.audio, Permission.storage].request();
  return statuses.values.any((status) => status.isGranted || status.isLimited);
}

/// Opens the app's system settings page, so the user can grant a permission
/// they denied permanently.
Future<void> openPermissionSettings() => openAppSettings();

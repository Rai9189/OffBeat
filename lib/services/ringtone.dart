import 'package:flutter/services.dart';

/// Talks to MainActivity.kt, which cuts the song (RingtoneCutter.kt), saves
/// the cut and sets it as a sound.
const _channel = MethodChannel('offbeat/permissions');

enum RingtoneType {
  ringtone('Phone'),
  notification('Notification'),
  alarm('Alarm');

  const RingtoneType(this.label);

  final String label;
}

/// Cuts [start]–[end] out of the song at [songPath] as an .m4a file, with
/// a one-second [fade] in and out, saves it in the phone's Ringtones,
/// Notifications or Alarms folder as [title] and, with [setDefault], makes
/// it the phone's sound of that [type]. Android only.
///
/// Returns the folder the file went to. Throws a [PlatformException] with
/// code 'denied' when "Modify system settings" isn't allowed.
Future<String> saveRingtone({
  required String songPath,
  required Duration start,
  required Duration end,
  required bool fade,
  required String title,
  required RingtoneType type,
  required bool setDefault,
}) async {
  final folder = await _channel.invokeMethod<String>('saveRingtone', {
    'path': songPath,
    'startMs': start.inMilliseconds,
    'endMs': end.inMilliseconds,
    'fade': fade,
    // Characters a file name can't hold.
    'title': title.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_'),
    'type': type.name,
    'setDefault': setDefault,
  });
  return folder!;
}

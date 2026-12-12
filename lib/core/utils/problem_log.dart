import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'friendly_error.dart';

/// What went wrong, in full, for the Details of an error message: the
/// friendly message hides it, but on another laptop it's the only clue.
String problemDetails(Object error) => switch (error) {
  final DetailedError e when e.details != null => e.details!,
  UserFacingError(:final message) => message,
  _ => error.toString(),
};

/// An error that carries the technical story behind its message.
abstract interface class DetailedError {
  String? get details;
}

/// Where [writeLog] keeps its lines: errors.log in the app's data folder.
Future<String> logPath() async =>
    p.join((await getApplicationSupportDirectory()).path, 'errors.log');

/// The write in progress; the next one waits for it. Two writes at once
/// (karaoke logs a few lines together) cut into each other's lines.
Future<void> _lastWrite = Future.value();

/// Adds [line] to errors.log, with the time. Never fails: a log that can't
/// be written must not break what it was writing about.
Future<void> writeLog(String line) {
  debugPrint(line);
  // Timed now, not when its turn comes.
  final stamped = '${DateTime.now().toIso8601String()}  $line\n';
  return _lastWrite = _lastWrite.then((_) => _append(stamped));
}

Future<void> _append(String stamped) async {
  try {
    final file = File(await logPath());
    // Kept small: the newest half stays once it grows past 256 KB.
    if (await file.exists() && await file.length() > 256 * 1024) {
      final text = await file.readAsString();
      await file.writeAsString(text.substring(text.length ~/ 2));
    }
    await file.writeAsString(stamped, mode: FileMode.append, flush: true);
  } catch (_) {}
}

/// Logs [error] from [what] (say "Download search") with its details.
Future<void> logProblem(String what, Object error) =>
    writeLog('$what failed: ${problemDetails(error)}');

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

/// An error whose [message] was written for the user: shown as it is.
abstract interface class UserFacingError {
  String get message;
}

/// Said when there's no internet (or the server can't be reached).
const offlineReason = 'No internet connection. Check your Wi-Fi and try again.';

/// Why [error] happened, in words for the user; null when it isn't one we
/// can explain (the caller then says something general).
String? errorReason(Object error) => switch (error) {
  UserFacingError(:final message) => message,
  SocketException() ||
  HandshakeException() ||
  TimeoutException() => offlineReason,
  HttpException(:final message) => _httpReason(message),
  PathNotFoundException() => 'The file was moved or deleted.',
  FileSystemException() => 'The file may be in use or read-only.',
  _ => null,
};

String _httpReason(String message) {
  final status = int.tryParse(
    RegExp(r'HTTP (\d{3})').firstMatch(message)?[1] ?? '',
  );
  if (status == null) return offlineReason; // Connection dropped.
  if (status >= 500) return 'The server is busy. Try again in a moment.';
  if (status == 404) return "It isn't there anymore.";
  return 'The site refused it. Try again later.';
}

/// "[what] [reason]": e.g. "Couldn't download the cover. No internet
/// connection…". [otherwise] is the reason when there's none to give. The
/// technical error goes to the debug log only.
String failureMessage(
  String what,
  Object error, {
  String otherwise = 'Try again.',
}) {
  debugPrint('$what $error');
  return '$what ${errorReason(error) ?? otherwise}';
}

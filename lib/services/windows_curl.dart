import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

/// Dart reads only the root certificates Windows already keeps, but Windows
/// fetches the rest the first time something needs them. On a laptop that
/// never needed GitHub's, Dart refused it ("unable to get local issuer
/// certificate") while the browser was fine. Windows' own curl checks
/// certificates the Windows way, so it takes over then.
bool curlCanHelp(Object error) =>
    Platform.isWindows && error is HandshakeException;

String get _curl => p.join(
  Platform.environment['SystemRoot'] ?? r'C:\Windows',
  'System32',
  'curl.exe',
);

/// Saves [url] to [path] with Windows' curl; [got] hears the bytes so far.
Future<void> curlToFile(
  String url,
  String path, {
  String? userAgent,
  void Function(int got)? got,
  int? maxBytes,
}) async {
  final process = await Process.start(_curl, [
    if (maxBytes != null) ...['--max-filesize', '$maxBytes'],
    '--fail',
    '--location',
    '--silent',
    '--show-error',
    '--connect-timeout',
    '15',
    if (userAgent != null) ...['--user-agent', userAgent],
    '--output',
    path,
    url,
  ]);
  final errors = StringBuffer();
  final err = process.stderr
      .transform(const SystemEncoding().decoder)
      .forEach(errors.write);
  process.stdout.drain<void>().ignore();
  final file = File(path);
  final watch = got == null
      ? null
      : Timer.periodic(const Duration(milliseconds: 300), (_) {
          if (file.existsSync()) got(file.lengthSync());
        });
  final code = await process.exitCode;
  watch?.cancel();
  await err;
  if (code != 0) {
    if (file.existsSync()) file.deleteSync();
    final status = RegExp(r'error: (\d{3})').firstMatch('$errors')?[1];
    // "HTTP 404" lets the friendly message say what it means.
    throw HttpException(
      '${status != null ? 'HTTP $status, ' : ''}curl exit $code: '
      '${errors.toString().trim()}',
      uri: Uri.tryParse(url),
    );
  }
}

/// [url]'s bytes, with Windows' curl.
Future<Uint8List> curlBytes(
  String url, {
  String? userAgent,
  int? maxBytes,
}) async {
  final dir = await Directory.systemTemp.createTemp('offbeat-curl');
  try {
    final path = p.join(dir.path, 'download');
    await curlToFile(url, path, userAgent: userAgent, maxBytes: maxBytes);
    return await File(path).readAsBytes();
  } finally {
    await dir.delete(recursive: true);
  }
}

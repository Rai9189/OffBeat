import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/core/utils/friendly_error.dart';
import 'package:offbeat/providers/song_editor_provider.dart';
import 'package:offbeat/services/downloader.dart';
import 'package:offbeat/services/sync.dart';

void main() {
  test('no internet reads as no internet', () {
    for (final error in [
      const SocketException("Failed host lookup: 'itunes.apple.com'"),
      TimeoutException('slow'),
      const HttpException('Connection closed before full header was received'),
    ]) {
      expect(errorReason(error), offlineReason);
    }
  });

  test('server answers', () {
    expect(errorReason(const HttpException('HTTP 503')), contains('busy'));
    expect(errorReason(const HttpException('HTTP 404')), contains("isn't"));
    expect(errorReason(const HttpException('HTTP 403')), contains('refused'));
  });

  test('files', () {
    expect(
      errorReason(const PathNotFoundException('a.mp3', OSError('', 2))),
      contains('moved or deleted'),
    );
    expect(
      errorReason(const FileSystemException('x', 'a.mp3', OSError('', 32))),
      contains('in use'),
    );
  });

  test('our own messages are shown as they are', () {
    expect(
      errorReason(const SyncException('Laptop stopped answering.')),
      'Laptop stopped answering.',
    );
    expect(errorReason(const DownloadException('Nope.')), 'Nope.');
    expect(errorReason(const WriteAccessDenied()), contains('All files'));
  });

  test('anything else gets the general reason, never the raw text', () {
    final message = failureMessage(
      "Couldn't share.",
      StateError('Bad state: _ImageCodec 0x7ff'),
    );
    expect(message, "Couldn't share. Try again.");
    expect(
      failureMessage("Couldn't sync.", const SocketException('x')),
      "Couldn't sync. $offlineReason",
    );
  });
}

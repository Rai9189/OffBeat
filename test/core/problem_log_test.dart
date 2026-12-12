import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/core/utils/problem_log.dart';
import 'package:offbeat/services/downloader.dart';

void main() {
  test('details show the technical story, else the error itself', () {
    expect(
      problemDetails(
        const DownloadException('Try again.', details: 'yt-dlp: HTTP 403'),
      ),
      'yt-dlp: HTTP 403',
    );
    expect(problemDetails(const DownloadException('No audio.')), 'No audio.');
    expect(
      problemDetails(const SocketException('Failed host lookup')),
      contains('Failed host lookup'),
    );
  });

  test('a failed tools setup says which step failed', () async {
    final dir = Directory.systemTemp.createTempSync('offbeat_tools_');
    addTearDown(() => dir.deleteSync(recursive: true));
    // A file where the tools folder should be: making it fails.
    final blocked = File('${dir.path}/tools')..writeAsStringSync('x');
    try {
      await Downloader(blocked.path).prepare();
      fail('should have failed');
    } on DownloadException catch (error) {
      expect(error.details, startsWith('Making the tools folder'));
      expect(error.message, isNotEmpty);
    }
  });

  test('lines written at once stay whole, in order', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final dir = Directory.systemTemp.createTempSync('offbeat_log_');
    addTearDown(() => dir.deleteSync(recursive: true));
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => dir.path,
        );

    await Future.wait([for (var i = 0; i < 40; i++) writeLog('line $i')]);

    final lines = File(await logPath()).readAsLinesSync();
    expect(lines.map((l) => l.split('  ').last), [
      for (var i = 0; i < 40; i++) 'line $i',
    ]);
  });
}

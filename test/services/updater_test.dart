import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/services/updater.dart';

void main() {
  test('versions compare by number, not by letter', () {
    expect(isNewer('1.10.0', '1.9.9'), isTrue);
    expect(isNewer('2.0.0', '1.99.99'), isTrue);
    expect(isNewer('1.6.3', '1.6.2'), isTrue);
    expect(isNewer('1.6.2', '1.6.2'), isFalse);
    expect(isNewer('1.6.1', '1.6.2'), isFalse);
    for (final odd in ['', '2', '2.0', '2.0.0-beta', 'x.y.z']) {
      expect(isNewer(odd, '1.0.0'), isFalse, reason: odd);
    }
  });

  test('reads a release, with or without notes', () {
    expect(parseRelease('{"tag_name":"v1.7.0","body":"Hi"}'), (
      version: '1.7.0',
      notes: 'Hi',
      file: null,
    ));
    expect(parseRelease('{"tag_name":"1.7.0","body":null}').notes, '');
  });

  test('picks the file for the device, only from our releases', () {
    String json(String name, {String? url, String? digest}) =>
        '{"tag_name":"v2.0.0","body":"","assets":[{"name":"$name","size":5,'
        '"browser_download_url":"${url ?? 'https://github.com/Rai9189/OffBeat/releases/download/v2.0.0/$name'}",'
        '"digest":${digest ?? '"sha256:${'a' * 64}"'}}]}';
    final zip = parseRelease(json('OffBeat-2.0.0-windows.zip'), windows: true);
    expect(zip.file?.bytes, 5);
    expect(zip.file?.sha256, 'a' * 64);
    expect(parseRelease(json('OffBeat-2.0.0.apk'), windows: true).file, isNull);
    expect(
      parseRelease(json('OffBeat-2.0.0.apk'), windows: false).file?.name,
      'OffBeat-2.0.0.apk',
    );
    for (final odd in [
      json('x.apk', url: 'https://example.com/x.apk'),
      json('x.apk', digest: 'null'),
      json('x.apk', digest: '"sha512:aa"'),
      json('../x.apk'),
    ]) {
      expect(parseRelease(odd, windows: false).file, isNull, reason: odd);
    }
  });

  test("the notes keep what's new and leave out how to install", () {
    final lines = noteLines(
      "## What's new\r\n\r\n**Laptop**\r\n- Now called `OffBeat.exe`\r\n"
      '\r\n## Install\r\n- Unzip it',
    );
    expect(lines, [
      (text: 'Laptop', heading: true, bullet: false),
      (text: 'Now called OffBeat.exe', heading: false, bullet: true),
    ]);
  });
}

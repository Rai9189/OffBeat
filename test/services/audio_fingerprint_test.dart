import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/services/audio_fingerprint.dart';

/// An MP3-ish file: an ID3v2 tag of [tagBytes], then [audio].
Uint8List mp3(List<int> audio, {int tagBytes = 20, bool v1 = false}) {
  final b = BytesBuilder()
    ..add([0x49, 0x44, 0x33, 4, 0, 0, 0, 0, 0, tagBytes])
    ..add(List.filled(tagBytes, 7))
    ..add(audio);
  if (v1) b.add([...'TAG'.codeUnits, ...List.filled(125, 1)]);
  return b.toBytes();
}

/// An M4A-ish file: ftyp, a moov of [moovBytes], then mdat with [audio].
Uint8List m4a(List<int> audio, {int moovBytes = 30}) {
  Uint8List box(String type, List<int> body) {
    final b = ByteData(8)..setUint32(0, 8 + body.length);
    return Uint8List.fromList([
      ...b.buffer.asUint8List(0, 4),
      ...type.codeUnits,
      ...body,
    ]);
  }

  return Uint8List.fromList([
    ...box('ftyp', 'M4A isom'.codeUnits),
    ...box('moov', List.filled(moovBytes, 3)),
    ...box('mdat', audio),
  ]);
}

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('fp_'));
  tearDown(() => dir.deleteSync(recursive: true));

  Future<String?> of(String name, Uint8List bytes) async {
    final f = File('${dir.path}/$name')..writeAsBytesSync(bytes);
    return audioFingerprint(f.path);
  }

  final sound = List.generate(200000, (i) => i * 31 % 251);
  final other = List.generate(200000, (i) => i * 17 % 253);

  test('MP3: renamed or retagged, still the same song', () async {
    final a = await of('a.mp3', mp3(sound));
    final b = await of('Renamed.mp3', mp3(sound, tagBytes: 90, v1: true));
    final c = await of('c.mp3', mp3(other));
    expect(a, isNotNull);
    expect(b, a);
    expect(c, isNot(a));
  });

  test('M4A: tags in moov change, the sound in mdat does not', () async {
    final a = await of('a.m4a', m4a(sound));
    final b = await of('b.m4a', m4a(sound, moovBytes: 500));
    expect(a, isNotNull);
    expect(b, a);
    expect(await of('c.m4a', m4a(other)), isNot(a));
  });

  test('unknown formats have none', () async {
    expect(await of('x.ogg', Uint8List.fromList(List.filled(100, 1))), isNull);
  });
}

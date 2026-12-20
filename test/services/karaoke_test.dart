import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/services/karaoke.dart';

/// A 16-bit .wav with the header decode.cpp writes.
Uint8List wav(List<int> samples, {int channels = 2}) {
  final data = ByteData(44 + samples.length * 2);
  void text(int at, String s) {
    for (var i = 0; i < s.length; i++) {
      data.setUint8(at + i, s.codeUnitAt(i));
    }
  }

  text(0, 'RIFF');
  data.setUint32(4, 36 + samples.length * 2, Endian.little);
  text(8, 'WAVEfmt ');
  data.setUint32(16, 16, Endian.little);
  data.setUint16(20, 1, Endian.little);
  data.setUint16(22, channels, Endian.little);
  data.setUint32(24, 44100, Endian.little);
  data.setUint32(28, 44100 * channels * 2, Endian.little);
  data.setUint16(32, channels * 2, Endian.little);
  data.setUint16(34, 16, Endian.little);
  text(36, 'data');
  data.setUint32(40, samples.length * 2, Endian.little);
  for (final (i, s) in samples.indexed) {
    data.setInt16(44 + i * 2, s, Endian.little);
  }
  return data.buffer.asUint8List();
}

List<int> samplesOf(String path) {
  final bytes = File(path).readAsBytesSync();
  return bytes.buffer.asInt16List(44).toList();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('mixVocals', () {
    test('puts back the share of the singer asked for', () {
      final song = Int16List.fromList([1000, -1000, 400, 0]);
      final music = Int16List.fromList([200, -200, 400, 100]);
      mixVocals(song, music, 0.5);
      expect(music, [600, -600, 400, 50]);
    });

    test('leaves the music alone at none, and never wraps around', () {
      final music = Int16List.fromList([32767, -32768]);
      mixVocals(Int16List.fromList([0, 0]), music, 0);
      expect(music, [32767, -32768]);
      mixVocals(Int16List.fromList([32767, -32768]), music, 0.5);
      expect(music, [32767, -32768]);
    });
  });

  test('a song edited since gets a new key', () {
    final time = DateTime(2026, 12, 9);
    final key = KaraokeFiles.keyFor('a.mp3', 100, time);
    expect(KaraokeFiles.keyFor('a.mp3', 100, time), key);
    expect(KaraokeFiles.keyFor('a.mp3', 101, time), isNot(key));
    expect(KaraokeFiles.keyFor('b.mp3', 100, time), isNot(key));
    expect(
      KaraokeFiles.keyFor('a.mp3', 100, time.add(const Duration(seconds: 1))),
      isNot(key),
    );
  });

  group('KaraokeFiles', () {
    late Directory dir;
    late KaraokeFiles files;
    late int decodes, separations;
    late List<String> calls;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('karaoke_test');
      files = KaraokeFiles(
        cache: Directory('${dir.path}/cache'),
        work: Directory('${dir.path}/work'),
      );
      decodes = separations = 0;
      calls = [];
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        const MethodChannel('offbeat/decode'),
        (call) async {
          decodes++;
          final args = call.arguments as Map;
          File(args['to'] as String).writeAsBytesSync(wav([1000, -1000]));
          return {'channels': 2, 'sampleRate': 44100};
        },
      );
      messenger.setMockMethodCallHandler(
        const MethodChannel('offbeat/separate'),
        (call) async {
          calls.add(call.method);
          if (call.method != 'separate') return null;
          separations++;
          final args = call.arguments as Map;
          expect(args['model'], 'model.onnx');
          File(args['to'] as String).writeAsBytesSync(wav([200, -200]));
          return null;
        },
      );
    });

    tearDown(() => dir.deleteSync(recursive: true));

    String song(String name) =>
        (File('${dir.path}/$name')..writeAsStringSync(name)).path;

    Future<String> make(String path, double vocals) =>
        files.make(path, vocals, model: 'model.onnx');

    test('plays the music alone at no vocals, kept in the cache', () async {
      final a = song('a.mp3');
      final music = await make(a, 0);
      expect(samplesOf(music), [200, -200]);
      expect(music, startsWith(files.cache.path));
      expect(await make(a, 0), music);
      expect(separations, 1);
    });

    test('mixes some of the singer back in, separating once', () async {
      final a = song('a.mp3');
      final half = await make(a, 0.5);
      expect(samplesOf(half), [600, -600]);
      expect(half, startsWith(files.work.path));
      await make(a, 0);
      expect(separations, 1);
      expect(decodes, 1);
    });

    test('asked twice at once, separates once', () async {
      final a = song('a.mp3');
      final made = await Future.wait([make(a, 0), make(a, 0)]);
      expect(made[0], made[1]);
      expect(separations, 1);
    });

    test('keeps the music made, but only wanted songs at work', () async {
      final a = song('a.mp3'), b = song('b.mp3');
      final halfA = await make(a, 0.5);
      final halfB = await make(b, 0.5);
      await files.keepOnly([a]);
      expect(File(halfA).existsSync(), isTrue);
      expect(File(halfB).existsSync(), isFalse);
      expect(await files.cacheSize(), greaterThan(0));
      await files.clear();
      expect(files.work.existsSync(), isFalse);
      await make(b, 0);
      expect(separations, 2, reason: 'the music was kept');
      await files.clearCache();
      expect(await files.cacheSize(), 0);
    });
  });

  group('carryOver', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('carry'));
    tearDown(() => dir.deleteSync(recursive: true));

    List<String> names() =>
        [for (final f in dir.listSync()) f.uri.pathSegments.last]..sort();

    test("renames the song's files to the new key, and no others", () async {
      for (final name in [
        'abc.wav',
        'abc-clean.wav',
        'abc-p3.m4a',
        'abc.wav.part',
        'abcd.wav',
        'xyz.wav',
      ]) {
        File('${dir.path}/$name').writeAsStringSync(name);
      }
      await KaraokeFiles.carryOver(dir, 'abc', 'new');
      expect(names(), [
        'abc.wav.part',
        'abcd.wav',
        'new-clean.wav',
        'new-p3.m4a',
        'new.wav',
        'xyz.wav',
      ]);
      expect(File('${dir.path}/new.wav').readAsStringSync(), 'abc.wav');
    });

    test('does nothing without an old key or a missing folder', () async {
      File('${dir.path}/abc.wav').writeAsStringSync('x');
      await KaraokeFiles.carryOver(dir, '', 'new');
      await KaraokeFiles.carryOver(Directory('${dir.path}/none'), 'abc', 'n');
      expect(names(), ['abc.wav']);
    });
  });
}

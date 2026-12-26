import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/services/karaoke.dart';
import 'package:offbeat/services/natural_vocals_cache.dart';
import 'package:offbeat/services/phone_karaoke.dart';
import 'package:offbeat/services/sync.dart' show SyncException;

Uint8List wav(List<int> samples) => Uint8List.fromList([
  ...List.filled(44, 0),
  ...Int16List.fromList(samples).buffer.asUint8List(),
]);

List<int> samplesOf(String path) =>
    File(path).readAsBytesSync().buffer.asInt16List(44).toList();

/// Both formats are the same bytes here.
class _Codec implements AudioCodec {
  int decodes = 0;
  @override
  Future<void> toWav(String from, String to) async {
    decodes++;
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await File(from).copy(to);
  }

  @override
  Future<void> toM4a(String from, String to) async => File(from).copy(to);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late PhoneKaraoke songs;
  late _Codec codec;
  late int asked, limit;
  late Completer<void>? gate;
  SyncException? problem;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('phone_karaoke');
    codec = _Codec();
    asked = 0;
    limit = 1 << 20;
    gate = null;
    problem = null;
    songs = PhoneKaraoke(
      cache: Directory('${dir.path}/cache'),
      work: Directory('${dir.path}/work'),
      codec: codec,
      limit: () async => limit,
      getParts:
          (
            path, {
            required music,
            required singer,
            required cancelled,
            progress,
          }) async {
            asked++;
            File(music).writeAsBytesSync(wav([200, -200]));
            if (gate case final gate?) {
              await Future.any([gate.future, cancelled]);
              if (!gate.isCompleted) throw const SyncException('Stopped');
            }
            if (problem case final problem?) throw problem;
            File(singer).writeAsBytesSync(wav([800, -800]));
          },
    );
  });
  tearDown(() => dir.deleteSync(recursive: true));

  String song(String name) =>
      (File('${dir.path}/$name')..writeAsStringSync(name)).path;
  List<String> kept() => songs.cache.existsSync()
      ? [for (final f in songs.cache.listSync()) f.uri.pathSegments.last]
      : [];

  test('is asked for once, then played without the laptop', () async {
    final a = song('a.mp3');
    expect(await songs.has(a), isFalse);
    final both = await Future.wait([songs.version(a, 0), songs.version(a, 0)]);
    expect(samplesOf(both.first), [200, -200]);
    expect(both.first, both.last);
    problem = const SyncException('The laptop is away');
    expect(await songs.version(a, 0), both.first);
    expect(asked, 1);
    expect(await songs.count(), 1);
  });

  test('some of the singer comes back, in step with the music', () async {
    final a = song('a.mp3');
    expect(samplesOf(await songs.version(a, 0.5)), [600, -600]);
    expect(samplesOf(await songs.version(a, 0.25)), [400, -400]);
    expect(codec.decodes, 2, reason: 'decoded once for every amount');
    final whole = await songs.decoded(a);
    expect(samplesOf(whole.song), [1000, -1000]);
    expect(samplesOf(whole.music), [200, -200]);
  });

  test('asked for many times at once, a song is decoded once', () async {
    final a = song('a.mp3');
    await songs.version(a, 0);
    final asks = <Future<({String song, String music})>>[];
    for (var i = 0; i < 12; i++) {
      asks.add(songs.decoded(a));
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    for (final whole in await Future.wait(asks)) {
      expect(samplesOf(whole.song), [1000, -1000]);
    }
    expect(codec.decodes, 2, reason: 'the music and the singer');
  });

  test('a copy that fails leaves nothing, and can be tried again', () async {
    final a = song('a.mp3');
    problem = const SyncException('The connection broke');
    await expectLater(songs.version(a, 0), throwsA(isA<SyncException>()));
    expect(kept(), isEmpty);
    problem = null;
    await songs.version(a, 0);
    expect(kept(), hasLength(2));
  });

  test('skipping past a song stops its copy; back again starts it', () async {
    final a = song('a.mp3');
    gate = Completer();
    final first = expectLater(
      songs.version(a, 0),
      throwsA(isA<SyncException>()),
    );
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await songs.keepOnly([song('b.mp3')]);
    final again = songs.version(a, 0);
    await first;
    gate!.complete();
    expect(samplesOf(await again), [200, -200]);
    expect(asked, 2);
  });

  test('past the limit the song played longest ago goes, whole', () async {
    final a = song('a.mp3'), b = song('b.mp3'), c = song('c.mp3');
    limit = 2 * 2 * 48; // Two songs of two files.
    await songs.version(a, 0);
    await songs.version(b, 0);
    for (final (path, day) in [(a, 2), (b, 1)]) {
      final key = await KaraokeFiles.keyOf(path);
      for (final part in ['music', 'singer']) {
        File('${songs.cache.path}/$key-$part.m4a')
            .setLastModifiedSync(DateTime(2026, 1, day));
      }
    }
    await songs.version(c, 0);
    expect(
      [
        for (final s in [a, b, c]) await songs.has(s),
      ],
      [true, false, true],
    );
    limit = 0;
    await songs.trim(keep: a);
    expect(await songs.count(), 1);
    expect(await songs.has(a), isTrue);
  });

  test('an edited song keeps its karaoke', () async {
    final a = song('a.mp3');
    await songs.version(a, 0);
    final from = await KaraokeFiles.keyOf(a);
    File(a).writeAsStringSync('new tags');
    expect(await songs.has(a), isFalse);
    await KaraokeFiles.carryOver(
      songs.cache,
      from,
      await KaraokeFiles.keyOf(a),
    );
    expect(await songs.has(a), isTrue);
  });

  test('a start clears what a closed app left half done', () async {
    final a = song('a.mp3');
    await songs.version(a, 0.5);
    File('${songs.cache.path}/x-music.m4a.new').writeAsStringSync('half');
    await songs.clear();
    expect(kept(), hasLength(2));
    expect(samplesOf(await songs.version(a, 0.5)), [600, -600]);
    await songs.clearCache();
    expect(await songs.cacheSize(), 0);
  });

  group('on the laptop', () {
    late KaraokeFiles files;
    late List<String> calls;
    Completer<void>? model;

    setUp(() {
      model = null;
      calls = [];
      files = KaraokeFiles(
        cache: Directory('${dir.path}/laptop'),
        work: Directory('${dir.path}/laptop_work'),
      );
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        const MethodChannel('offbeat/decode'),
        (call) async {
          File((call.arguments as Map)['to'] as String)
              .writeAsBytesSync(wav([1000, -1000]));
          return null;
        },
      );
      messenger.setMockMethodCallHandler(
        const MethodChannel('offbeat/separate'),
        (call) async {
          calls.add(call.method);
          if (call.method == 'cancel') {
            model?.completeError(PlatformException(code: 'cancelled'));
          }
          if (call.method != 'separate') return null;
          await model?.future;
          final args = call.arguments as Map;
          final from = samplesOf(args['from'] as String);
          File(args['to'] as String)
              .writeAsBytesSync(wav([for (final s in from) s ~/ 2]));
          return null;
        },
      );
    });

    Future<({String music, String singer})> make(
      String path, [
      Future<void>? gone,
    ]) => makeParts(
      files,
      path,
      Directory('${dir.path}/send'),
      model: 'm',
      progress: (_) {},
      gone: gone ?? Completer<void>().future,
      codec: codec,
    );

    test('music and singer together are the song', () async {
      final parts = await make(song('a.mp3'));
      expect(samplesOf(parts.music), [250, -250]);
      expect(samplesOf(parts.singer), [750, -750]);
      // Only what is sent is left, and what the laptop keeps itself.
      expect(Directory('${dir.path}/send').listSync(), hasLength(2));
      expect(files.work.listSync(), isEmpty);
    });

    test('files left from a broken send go the next time', () async {
      final send = Directory('${dir.path}/send')..createSync();
      final old = File('${send.path}/1-music.m4a')..writeAsStringSync('x');
      old.setLastModifiedSync(
        DateTime.now().subtract(const Duration(hours: 2)),
      );
      // Maybe being sent to another phone right now.
      final fresh = File('${send.path}/2-music.m4a')..writeAsStringSync('x');
      await make(song('a.mp3'));
      expect(old.existsSync(), isFalse);
      expect(fresh.existsSync(), isTrue);
    });

    test("the laptop's own player doesn't stop the phone's song", () async {
      model = Completer();
      final a = song('a.mp3');
      final made = make(a);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      await files.keepOnly([song('b.mp3')]);
      expect(calls, isNot(contains('cancel')));
      model!.complete();
      expect(samplesOf((await made).music), [250, -250]);
    });

    test('a phone that goes before its turn never gets one', () async {
      await expectLater(make(song('a.mp3'), Future.value()), throwsA(anything));
      expect(calls, isNot(contains('separate')));
    });

    test('a phone that goes stops the model', () async {
      model = Completer();
      final gone = Completer<void>();
      final made = expectLater(
        make(song('a.mp3'), gone.future),
        throwsA(anything),
      );
      while (!calls.contains('separate')) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      gone.complete();
      await made;
      expect(calls, contains('cancel'));
      expect(Directory('${dir.path}/send').listSync(), isEmpty);
    });
  });
}

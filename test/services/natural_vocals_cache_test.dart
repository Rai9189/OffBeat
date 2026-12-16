import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/services/natural_vocals.dart';
import 'package:offbeat/services/natural_vocals_cache.dart';
import 'package:path/path.dart' as p;

/// Copies instead of decoding and encoding, and counts the calls.
class _FakeCodec extends AudioCodec {
  int toWavCalls = 0;
  bool fail = false;

  @override
  Future<void> toWav(String from, String to) async {
    toWavCalls++;
    if (fail) throw Exception('cannot read');
    await File(from).copy(to);
  }

  @override
  Future<void> toM4a(String from, String to) async {
    await File(from).copy(to);
  }
}

void main() {
  late Directory dir;
  late Directory cache;
  late Directory work;
  late String song;
  late _FakeCodec codec;
  late List<VocalShift> shifts;

  /// Copies [VocalShift.from] to [VocalShift.to] once [gate] (when given)
  /// lets it, as the library would after shifting; false when stopped.
  Completer<void>? gate;
  Future<bool> fakeShift(
    VocalShift shift,
    void Function(double) progress,
  ) async {
    shifts.add(shift);
    progress(0.5);
    if (gate != null) await gate!.future;
    if (shift.stopped) return false;
    await File(shift.from).copy(shift.to);
    progress(1);
    return true;
  }

  NaturalVocalsCache make({int limit = 300 << 20}) => NaturalVocalsCache(
    cache: cache,
    work: work,
    codec: codec,
    shifter: fakeShift,
    limit: limit,
  );

  setUp(() {
    dir = Directory.systemTemp.createTempSync('natural_vocals_cache_');
    cache = Directory(p.join(dir.path, 'cache'));
    work = Directory(p.join(dir.path, 'work'));
    song = p.join(dir.path, 'song.mp3');
    File(song).writeAsBytesSync(List.filled(1000, 7));
    codec = _FakeCodec();
    shifts = [];
    gate = null;
  });
  tearDown(() => dir.deleteSync(recursive: true));

  const up2 = VocalSettings(semitones: 2);

  test('nothing to change: the song itself, nothing made', () async {
    expect(await make().make(song, const VocalSettings()), song);
    expect(codec.toWavCalls, 0);
  });

  test('made once, then taken from the cache; no work files left', () async {
    final vocals = make();
    final seen = <double>[];
    final first = await vocals.make(song, up2, progress: seen.add);
    expect(first, isNotNull);
    expect(File(first!).existsSync(), isTrue);
    expect(p.isWithin(cache.path, first), isTrue);
    expect(seen.first, 0);
    expect(seen, contains(0.55)); // Halfway through the shift.
    expect(seen.last, 1);
    expect(work.listSync(), isEmpty);

    expect(await vocals.make(song, up2), first);
    expect(codec.toWavCalls, 1);
  });

  test('other settings, another file', () async {
    final vocals = make();
    final a = await vocals.make(song, up2);
    final b = await vocals.make(song, const VocalSettings(semitones: -2));
    final c = await vocals.make(song, const VocalSettings(formant: 2));
    final d = await vocals.make(
      song,
      const VocalSettings(semitones: 2, keepVoice: false),
    );
    expect({a, b, c, d}, hasLength(4));
  });

  test('an edited song is made again', () async {
    final vocals = make();
    final before = await vocals.make(song, up2);
    File(song).writeAsBytesSync(List.filled(2000, 8));
    final after = await vocals.make(song, up2);
    expect(after, isNot(before));
    expect(codec.toWavCalls, 2);
  });

  test('asked twice at once: made once', () async {
    final vocals = make();
    gate = Completer();
    final a = vocals.make(song, up2);
    final b = vocals.make(song, up2);
    await Future<void>.delayed(Duration.zero);
    gate!.complete();
    expect(await a, await b);
    expect(codec.toWavCalls, 1);
  });

  test('stop: null, nothing kept, no work files left', () async {
    final vocals = make();
    gate = Completer();
    final made = vocals.make(song, up2);
    while (shifts.isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    vocals.stop();
    gate!.complete();
    expect(await made, isNull);
    expect(cache.listSync(), isEmpty);
    expect(work.listSync(), isEmpty);
    // Asked again later, it is made.
    gate = null;
    expect(await vocals.make(song, up2), isNotNull);
  });

  test('asked again right after a stop: made, not given up', () async {
    final vocals = make();
    gate = Completer();
    final stopped = vocals.make(song, up2);
    while (shifts.isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    vocals.stop();
    final again = vocals.make(song, up2);
    gate!.complete();
    expect(await stopped, isNull);
    final made = await again;
    expect(made, isNotNull);
    expect(File(made!).existsSync(), isTrue);
    expect(work.listSync(), isEmpty);
  });

  test('a song that cannot be read: throws, leaves nothing', () async {
    codec.fail = true;
    await expectLater(make().make(song, up2), throwsException);
    expect(cache.listSync(), isEmpty);
    expect(work.listSync(), isEmpty);
  });

  test('past the limit, the songs played longest ago go', () async {
    // Each made file is 1000 bytes: room for two.
    final vocals = make(limit: 2500);
    final a = (await vocals.make(song, up2))!;
    File(a).setLastModifiedSync(DateTime(2020));
    final b = (await vocals.make(song, const VocalSettings(semitones: 3)))!;
    File(b).setLastModifiedSync(DateTime(2021));
    // Played again: a goes to the front.
    expect(await vocals.make(song, up2), a);
    final c = (await vocals.make(song, const VocalSettings(semitones: 4)))!;
    expect(File(c).existsSync(), isTrue);
    expect(File(a).existsSync(), isTrue);
    expect(File(b).existsSync(), isFalse);
  });
}

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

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

/// A .wav with a 44-byte header and [samples].
Uint8List _wav(List<int> samples) {
  final bytes = Uint8List(44 + samples.length * 2);
  bytes.buffer.asInt16List(44).setAll(0, samples);
  return bytes;
}

List<int> _samplesOf(String path) =>
    File(path).readAsBytesSync().buffer.asInt16List(44);

/// Writes the music as the song with its singer at [music] of each sample.
/// Done at once, making nothing.
class _Made implements LiveShift {
  @override
  Future<bool> get done async => true;
  @override
  int get voicePitch => 0;
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      super.noSuchMethod(invocation);
}

class _FakeSeparator implements VocalSeparator {
  bool isReady = true;
  bool fail = false;
  int calls = 0;
  int doneCalls = 0;
  final cancelled = <String>[];

  /// When set, taking apart waits for it (and fails with it).
  Completer<void>? gate;
  late Directory dir;

  @override
  Future<bool> ready(String path) async => isReady;

  @override
  Future<String?> song(String path) async => own;

  /// The song as the phone puts it together from its parts.
  String? own;

  @override
  Future<String> music(String path, void Function(double) progress) async {
    calls++;
    await gate?.future;
    if (fail) throw Exception('mono');
    progress(1);
    final to = p.join(dir.path, 'music.wav');
    File(to).writeAsBytesSync(_wav([for (final s in _samplesOf(path)) s ~/ 2]));
    return to;
  }

  @override
  Future<String?> made(String path) async => null;

  @override
  Future<void> cancel(String path) async => cancelled.add(path);

  @override
  Future<void> done() async => doneCalls++;
}

/// Waits for [done]: files are read and written along the way.
Future<void> _until(bool Function() done) async {
  while (!done()) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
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

  group('only the singer changes colour', () {
    late _FakeSeparator separator;
    const samples = [1000, -2000, 3000, -4000, 500, 600];
    const colour = VocalSettings(semitones: 2, formant: 3);

    NaturalVocalsCache split() => NaturalVocalsCache(
      cache: cache,
      work: work,
      codec: codec,
      shifter: fakeShift,
      separator: separator,
    );

    setUp(() {
      File(song).writeAsBytesSync(_wav(samples));
      separator = _FakeSeparator()..dir = dir;
    });

    test(
      'the singer gets notes and colour, the music only the notes',
      () async {
        final made = (await split().make(song, colour))!;
        expect(p.basename(made), endsWith('c.m4a'));
        expect(shifts, hasLength(2));
        final (singer, music) = (shifts[0], shifts[1]);
        expect(
          (
            singer.semitones,
            singer.formant,
            singer.keepVoice,
            singer.voiceOnly,
          ),
          (2, 3, true, true),
        );
        expect(
          (music.semitones, music.formant, music.keepVoice, music.voiceOnly),
          (2, 0, false, false),
        );
        // Put back together, the song is whole again (the fake shift copies).
        expect(_samplesOf(made), samples);
        expect(separator.doneCalls, 1);
        expect(work.listSync(), isEmpty);
      },
    );

    test('colour only: the music is not moved at all', () async {
      final made = (await split().make(
        song,
        const VocalSettings(formant: -2),
      ))!;
      expect(shifts, hasLength(1));
      expect(shifts.single.formant, -2);
      expect(_samplesOf(made), samples);
    });

    test(
      'notes with natural vocals at normal colour: singer and music split',
      () async {
        final made = (await split().make(song, up2))!;
        expect(separator.calls, 1);
        expect(p.basename(made), endsWith('c.m4a'));
        expect(shifts, hasLength(2));
        final (singer, music) = (shifts[0], shifts[1]);
        expect(
          (
            singer.semitones,
            singer.formant,
            singer.keepVoice,
            singer.voiceOnly,
          ),
          (2, 0, true, true),
        );
        expect(
          (music.semitones, music.formant, music.keepVoice, music.voiceOnly),
          (2, 0, false, false),
        );
        expect(_samplesOf(made), samples);
      },
    );

    test(
      'notes without natural vocals: the whole song moves, nothing taken apart',
      () async {
        final made = (await split().make(
          song,
          const VocalSettings(semitones: 2, keepVoice: false),
        ))!;
        expect(separator.calls, 0);
        expect(p.basename(made), isNot(endsWith('c.m4a')));
      },
    );

    test('no model yet: the whole song moves, as before', () async {
      separator.isReady = false;
      final made = (await split().make(song, colour))!;
      expect(separator.calls, 0);
      expect(shifts.single.formant, 3);
      expect(p.basename(made), isNot(endsWith('c.m4a')));
    });

    test('taking apart fails (a mono song): the whole song moves', () async {
      separator.fail = true;
      final made = (await split().make(song, colour))!;
      expect(shifts.single.formant, 3);
      expect(p.basename(made), isNot(endsWith('c.m4a')));
      expect(File(made).existsSync(), isTrue);
      expect(work.listSync(), isEmpty);
    });

    test('another colour meanwhile: taken apart only once', () async {
      final gate = separator.gate = Completer<void>();
      final songs = split();
      final first = songs.make(song, colour);
      await _until(() => separator.calls == 1);

      songs.stop(keepSplit: song);
      final told = <double>[];
      final second = songs.make(
        song,
        const VocalSettings(semitones: 2, formant: 5),
        progress: told.add,
      );
      // Told just before it takes the song apart.
      await _until(() => told.contains(0.1));
      gate.complete();

      expect(await first, isNull);
      expect(_samplesOf((await second)!), samples);
      expect(separator.calls, 1);
      expect(separator.cancelled, isEmpty);
      expect(separator.doneCalls, 1);
      expect(shifts.map((s) => s.formant), isNot(contains(3)));
      expect(told, contains(0.5));
      expect(work.listSync(), isEmpty);
    });

    test('asked again after a stop: taken apart anew, not failed', () async {
      final gate = separator.gate = Completer<void>();
      final songs = split();
      final first = songs.make(song, colour);
      await _until(() => separator.calls == 1);
      songs.stop();
      expect(separator.cancelled, [song]);

      final told = <double>[];
      final second = songs.make(
        song,
        const VocalSettings(formant: 5),
        progress: told.add,
      );
      await _until(() => told.contains(0.1));
      expect(separator.calls, 1);
      separator.gate = null;
      gate.completeError(Exception('cancelled'));

      expect(await first, isNull);
      expect(p.basename((await second)!), endsWith('c.m4a'));
      expect(separator.calls, 2);
    });
  });

  test('made live from parts, there is a folder to write in', () async {
    final whole = p.join(dir.path, 'whole.wav');
    LiveShift? asked;
    final songs = NaturalVocalsCache(
      cache: cache,
      work: work,
      codec: codec,
      separator: _FakeSeparator()
        ..dir = dir
        ..own = whole,
      live: (shift) {
        asked = shift;
        return _Made();
      },
    );
    await songs.startLive(
      song,
      const VocalSettings(formant: 3),
      start: Duration.zero,
      music: 'music.wav',
    );
    expect(asked!.song, whole);
    expect(asked!.music, 'music.wav');
    expect(Directory(p.dirname(asked!.file)).existsSync(), isTrue);
    // The whole song changed: the phone's own decoding, as before.
    await songs.startLive(
      song,
      const VocalSettings(formant: 3),
      start: Duration.zero,
    );
    expect(asked!.song, isNot(whole));
  });

  test('samples are taken apart and put together', () {
    final a = Int16List.fromList([100, -100, 32000, -32000]);
    subtractSamples(a, Int16List.fromList([50, 50, -1000, 1000]));
    expect(a, [50, -150, 32767, -32768]);
    addSamples(a, Int16List.fromList([10, 10]));
    expect(a, [60, -140, 32767, -32768]);
  });
}

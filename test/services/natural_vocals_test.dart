import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/services/natural_vocals.dart';
import 'package:path/path.dart' as p;

/// The library from a Windows build (`flutter build windows` or `run`), as
/// the tests run on the laptop; without one these tests are skipped.
String? _builtLibrary() {
  if (!Platform.isWindows) return null;
  for (final mode in ['Release', 'Profile', 'Debug']) {
    for (final folder in ['runner', 'offbeat_stretch']) {
      final path = p.join(
        'build',
        'windows',
        'x64',
        folder,
        mode,
        'offbeat_stretch.dll',
      );
      if (File(path).existsSync()) return File(path).absolute.path;
    }
  }
  return null;
}

const _rate = 44100;

/// A 16-bit stereo .wav of a [hz] tone, [seconds] long.
Uint8List _toneWav(double hz, double seconds) {
  final frames = (seconds * _rate).round();
  final data = ByteData(44 + frames * 4);
  void ascii(int at, String text) {
    for (var i = 0; i < text.length; i++) {
      data.setUint8(at + i, text.codeUnitAt(i));
    }
  }

  ascii(0, 'RIFF');
  data.setUint32(4, 36 + frames * 4, Endian.little);
  ascii(8, 'WAVEfmt ');
  data.setUint32(16, 16, Endian.little);
  data.setUint16(20, 1, Endian.little);
  data.setUint16(22, 2, Endian.little);
  data.setUint32(24, _rate, Endian.little);
  data.setUint32(28, _rate * 4, Endian.little);
  data.setUint16(32, 4, Endian.little);
  data.setUint16(34, 16, Endian.little);
  ascii(36, 'data');
  data.setUint32(40, frames * 4, Endian.little);
  for (var i = 0; i < frames; i++) {
    final v = (sin(2 * pi * hz * i / _rate) * 12000).round();
    data.setInt16(44 + i * 4, v, Endian.little);
    data.setInt16(46 + i * 4, v, Endian.little);
  }
  return data.buffer.asUint8List();
}

/// The left channel of a 16-bit stereo .wav written by the library.
Int16List _left(File wav) {
  final bytes = wav.readAsBytesSync();
  final all = bytes.buffer.asInt16List(44, (bytes.length - 44) ~/ 2);
  return Int16List.fromList([for (var i = 0; i < all.length; i += 2) all[i]]);
}

/// The tone's pitch, from how often it crosses zero (middle second only).
double _hz(Int16List samples) {
  final from = samples.length ~/ 2 - _rate ~/ 2;
  var crossings = 0;
  for (var i = from + 1; i < from + _rate; i++) {
    if ((samples[i - 1] < 0) != (samples[i] < 0)) crossings++;
  }
  return crossings / 2;
}

double _rms(Int16List samples) {
  var sum = 0.0;
  for (final s in samples) {
    sum += s * s.toDouble();
  }
  return sqrt(sum / samples.length);
}

void main() {
  final library = _builtLibrary();
  final skip = library == null
      ? 'needs offbeat_stretch.dll from a Windows build'
      : false;
  late Directory dir;
  late String tone;

  setUpAll(() => VocalShift.libraryPath = library);
  setUp(() {
    dir = Directory.systemTemp.createTempSync('natural_vocals_');
    tone = p.join(dir.path, 'tone.wav');
    File(tone).writeAsBytesSync(_toneWav(440, 3));
  });
  tearDown(() => dir.deleteSync(recursive: true));

  // keepVoice is off: a bare tone has no voice, and keeping its "colour"
  // (one peak at 440 Hz) would fade the tone moved away from it.
  test('moves the notes, keeps the length and the loudness', () async {
    final out = p.join(dir.path, 'up.wav');
    final seen = <double>[];
    final done = await VocalShift(
      from: tone,
      to: out,
      semitones: 12,
      keepVoice: false,
    ).run(progress: seen.add);
    expect(done, isTrue);
    expect(seen.last, 1);
    final shifted = _left(File(out));
    final original = _left(File(tone));
    expect(shifted.length, original.length);
    expect(_hz(shifted), closeTo(880, 880 * 0.03));
    expect(_rms(shifted) / _rms(original), closeTo(1, 0.1));
  }, skip: skip);

  test('formant alone leaves the notes where they are', () async {
    final out = p.join(dir.path, 'thin.wav');
    await VocalShift(from: tone, to: out, formant: 6, keepVoice: false).run();
    expect(_hz(_left(File(out))), closeTo(440, 440 * 0.03));
  }, skip: skip);

  test('a voice on its own: measured, the notes still stay put', () async {
    final out = p.join(dir.path, 'voice.wav');
    final done = await VocalShift(
      from: tone,
      to: out,
      formant: -6,
      voiceOnly: true,
    ).run();
    expect(done, isTrue);
    expect(_hz(_left(File(out))), closeTo(440, 440 * 0.03));
  }, skip: skip);

  test('takes names in any script', () async {
    final from = p.join(dir.path, '夜に駆ける.wav');
    File(tone).copySync(from);
    final out = p.join(dir.path, 'ヨル -2.wav');
    expect(await VocalShift(from: from, to: out, semitones: -2).run(), isTrue);
    expect(File(out).lengthSync(), File(from).lengthSync());
  }, skip: skip);

  test('stop: returns false and leaves nothing behind', () async {
    final out = p.join(dir.path, 'stopped.wav');
    final shift = VocalShift(from: tone, to: out, semitones: 3)..stop();
    expect(await shift.run(), isFalse);
    expect(File(out).existsSync(), isFalse);
  }, skip: skip);

  test('a file that is not a .wav: says so, leaves nothing behind', () async {
    final notWav = p.join(dir.path, 'song.mp3');
    File(notWav).writeAsStringSync('ID3 not a wav at all');
    final out = p.join(dir.path, 'out.wav');
    await expectLater(
      VocalShift(from: notWav, to: out, semitones: 2).run(),
      throwsA(isA<VocalShiftException>()),
    );
    expect(File(out).existsSync(), isFalse);
  }, skip: skip);

  // A copy as it is would play without the pitch: the player moves it.
  test('a very short sound is refused, and leaves no file', () async {
    final short = p.join(dir.path, 'blip.wav');
    File(short).writeAsBytesSync(_toneWav(440, 0.05));
    final out = p.join(dir.path, 'blip_out.wav');
    await expectLater(
      VocalShift(from: short, to: out, semitones: 5).run(),
      throwsA(isA<VocalShiftException>()),
    );
    expect(File(out).existsSync(), isFalse);
  }, skip: skip);

  group('made while it plays', () {
    /// Shifts the tone from [start] on.
    LiveShift live({Duration start = Duration.zero, String? music}) =>
        LiveShift(
          song: tone,
          music: music,
          file: p.join(dir.path, 'live.wav'),
          start: start,
          semitones: 12,
          keepVoice: false,
        );

    setUp(() => File(tone).writeAsBytesSync(_toneWav(440, 8)));

    test('whole in the end: length, notes, loudness, no gap', () async {
      final shift = live(start: const Duration(seconds: 4));
      expect(await shift.done, isTrue);
      expect(shift.finished, isTrue);
      final made = _left(File(shift.file));
      final original = _left(File(tone));
      expect(made.length, original.length);
      expect(_hz(made), closeTo(880, 880 * 0.03));
      expect(_rms(made) / _rms(original), closeTo(1, 0.1));
      // Also where the two parts meet, just after 4 s: no silence, no jump.
      const step = _rate ~/ 50;
      for (var at = 3 * _rate; at < 5 * _rate; at += step) {
        final part = Int16List.sublistView(made, at, at + step);
        expect(_rms(part) / _rms(original), closeTo(1, 0.35), reason: '$at');
      }
      var jump = 0;
      for (var i = 3 * _rate; i < 5 * _rate; i++) {
        jump = max(jump, (made[i] - made[i - 1]).abs());
      }
      // The steepest an 880 Hz tone of this loudness gets, and some.
      expect(jump, lessThan(12000 * 2 * pi * 880 / _rate * 1.3));
    });

    test('can be played only where it is made', () async {
      final shift = live(start: const Duration(seconds: 4));
      final done = shift.done;
      expect(shift.canPlay(const Duration(seconds: 1)), isFalse);
      while (!shift.canPlay(const Duration(seconds: 5)) && !shift.finished) {
        await Future<void>.delayed(const Duration(milliseconds: 2));
      }
      shift.stop();
      if (!await done) {
        expect(shift.canPlay(const Duration(seconds: 1)), isFalse);
        expect(shift.canPlay(const Duration(seconds: 5)), isTrue);
      }
    });

    test('with its music, the song minus the singer stays in place', () async {
      // The "singer" is what the song has more than the music: nothing.
      final music = p.join(dir.path, 'music.wav');
      File(music).writeAsBytesSync(_toneWav(440, 8));
      final shift = LiveShift(
        song: tone,
        music: music,
        file: p.join(dir.path, 'live.wav'),
        start: const Duration(seconds: 2),
        formant: 4,
      );
      expect(await shift.done, isTrue);
      final made = _left(File(shift.file));
      final original = _left(File(tone));
      for (var i = 0; i < made.length; i += 97) {
        expect(made[i], closeTo(original[i], 2), reason: '$i');
      }
    });

    test('too short, or no song: throws', () async {
      File(tone).writeAsBytesSync(_toneWav(440, 0.05));
      await expectLater(live().done, throwsA(isA<VocalShiftException>()));
      File(tone).deleteSync();
      await expectLater(live().done, throwsA(isA<VocalShiftException>()));
    });
  }, skip: skip);
}

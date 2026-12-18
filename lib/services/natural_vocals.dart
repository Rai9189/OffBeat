import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

/// Natural vocals: moves a song's pitch while the singer keeps their own
/// voice, or moves only the voice's colour (thinner or heavier). Done by
/// native/stretch/offbeat_stretch.cpp (Signalsmith Stretch), the same on
/// Android and Windows, from one 16-bit .wav into another.
class VocalShift {
  VocalShift({
    required this.from,
    required this.to,
    this.semitones = 0,
    this.formant = 0,
    this.keepVoice = true,
    this.voiceOnly = false,
  });

  /// The 16-bit .wav to read.
  final String from;

  /// The 16-bit .wav to write.
  final String to;

  /// How far the notes move; 12 is an octave up.
  final double semitones;

  /// How far the voice's colour moves: up is thinner, down heavier.
  final double formant;

  /// Keeps the voice's colour while the notes move.
  final bool keepVoice;

  /// [from] is the singer alone (taken apart from the music): their own
  /// pitch is measured and the colour moves around it, more smoothly.
  final bool voiceOnly;

  /// Where the library is, when not beside the app (for tests).
  static String? libraryPath;

  // Two int32s the native side shares with us: progress in thousandths,
  // and a flag asking it to stop.
  Pointer<Int32>? _control;
  bool _stopped = false;

  /// Shifts [from] into [to]. [progress] goes from 0 to 1 along the way.
  /// Returns false when [stop] was called (nothing is left at [to]), and
  /// throws a [VocalShiftException] when it fails.
  Future<bool> run({void Function(double progress)? progress}) async {
    if (_control != null) throw StateError('Already running');
    final lib = _Native.open();
    final control = lib.alloc(8).cast<Int32>();
    _control = control;
    if (_stopped) control[1] = 1;
    final timer = progress == null
        ? null
        : Timer.periodic(
            const Duration(milliseconds: 100),
            (_) => progress(control[0] / 1000),
          );
    try {
      final result = await _shiftInIsolate(
        _Job(
          from,
          to,
          semitones,
          formant,
          keepVoice,
          voiceOnly,
          control.address,
        ),
      );
      if (result == 1) {
        await _delete(to);
        return false;
      }
      if (result != 0) {
        await _delete(to);
        throw VocalShiftException(switch (result) {
          -1 => "The song couldn't be read",
          -2 => 'The song is not a 16-bit .wav',
          -4 => 'The song is too short to change',
          _ => "The shifted song couldn't be saved",
        });
      }
      progress?.call(1);
      return true;
    } finally {
      timer?.cancel();
      _control = null;
      lib.free(control.cast());
    }
  }

  /// Whether [stop] was called.
  bool get stopped => _stopped;

  /// Asks a [run] to stop soon; it then returns false.
  void stop() {
    _stopped = true;
    _control?[1] = 1;
  }

  static Future<void> _delete(String path) async {
    try {
      await File(path).delete();
    } on FileSystemException {
      // Never made.
    }
  }
}

class VocalShiftException implements Exception {
  const VocalShiftException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// What the isolate needs: plain values only, so it can be sent.
class _Job {
  const _Job(
    this.from,
    this.to,
    this.semitones,
    this.formant,
    this.keepVoice,
    this.voiceOnly,
    this.control,
  );
  final String from;
  final String to;
  final double semitones;
  final double formant;
  final bool keepVoice;
  final bool voiceOnly;
  final int control;
}

/// Runs the shift on another isolate: it takes seconds. Top-level, so the
/// closure carries only [job].
Future<int> _shiftInIsolate(_Job job) => Isolate.run(() => _shift(job));

int _shift(_Job job) {
  final lib = _Native.open();
  final from = lib.string(job.from);
  final to = lib.string(job.to);
  try {
    return lib.shiftWav(
      from,
      to,
      job.semitones,
      job.formant,
      job.keepVoice ? 1 : 0,
      job.voiceOnly ? 1 : 0,
      Pointer<Int32>.fromAddress(job.control),
    );
  } finally {
    lib.free(from.cast());
    lib.free(to.cast());
  }
}

/// The library's functions.
class _Native {
  _Native(DynamicLibrary lib)
    : alloc = lib
          .lookupFunction<
            Pointer<Void> Function(Int64),
            Pointer<Void> Function(int)
          >('ob_alloc'),
      free = lib
          .lookupFunction<
            Void Function(Pointer<Void>),
            void Function(Pointer<Void>)
          >('ob_free'),
      shiftWav = lib
          .lookupFunction<
            Int32 Function(
              Pointer<Uint8>,
              Pointer<Uint8>,
              Double,
              Double,
              Int32,
              Int32,
              Pointer<Int32>,
            ),
            int Function(
              Pointer<Uint8>,
              Pointer<Uint8>,
              double,
              double,
              int,
              int,
              Pointer<Int32>,
            )
          >('ob_shift_wav');

  final Pointer<Void> Function(int bytes) alloc;
  final void Function(Pointer<Void> memory) free;
  final int Function(
    Pointer<Uint8> from,
    Pointer<Uint8> to,
    double semitones,
    double formant,
    int keepVoice,
    int voiceOnly,
    Pointer<Int32> control,
  )
  shiftWav;

  static _Native? _opened;

  static _Native open() => _opened ??= _Native(
    DynamicLibrary.open(
      VocalShift.libraryPath ??
          (Platform.isWindows
              ? 'offbeat_stretch.dll'
              : Platform.isAndroid
              ? 'liboffbeat_stretch.so'
              : throw UnsupportedError('Natural vocals: Android and Windows')),
    ),
  );

  /// [text] as a NUL-ended UTF-8 string; give it back with [free].
  Pointer<Uint8> string(String text) {
    final bytes = utf8.encode(text);
    final memory = alloc(bytes.length + 1).cast<Uint8>();
    memory.asTypedList(bytes.length + 1)
      ..setAll(0, bytes)
      ..[bytes.length] = 0;
    return memory;
  }
}

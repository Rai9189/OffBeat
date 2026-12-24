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
        throw VocalShiftException.of(result);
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

/// A song's natural vocals made while it plays: [file] has the song's full
/// length at once and is filled in from where the song is now to its end,
/// then from its beginning. See ob_shift_live in offbeat_stretch.cpp.
class LiveShift {
  LiveShift({
    required this.song,
    required this.file,
    required this.start,
    this.music,
    this.semitones = 0,
    this.formant = 0,
    this.keepVoice = true,
    this.voicePitch = 0,
  });

  /// The song as a 16-bit .wav.
  final String song;

  /// The song without its singer, with the same samples: only the singer
  /// then changes colour. Null: the whole song does.
  final String? music;

  /// The 16-bit .wav to write.
  final String file;
  final Duration start;
  final double semitones;
  final double formant;
  final bool keepVoice;

  /// The singer's own pitch as measured for this song before, to save
  /// measuring it again; 0 when it wasn't.
  int voicePitch;

  Pointer<Int32>? _control;
  bool _stopped = false;
  bool _finished = false;
  int _from = 0;
  int _to = 0;

  /// The part made so far, in ms.
  (int, int) get _made {
    final control = _control;
    return control == null ? (_from, _to) : (control[2], control[3]);
  }

  /// Whether the whole song is there.
  bool get finished => _finished;

  /// Whether the song can be played from [position] on: made already, with
  /// some to spare as the player reads ahead.
  bool canPlay(Duration position, {Duration ahead = Duration.zero}) {
    if (_finished) return true;
    final (from, to) = _made;
    return position.inMilliseconds >= from &&
        (position + ahead).inMilliseconds <= to;
  }

  /// Makes the song; false when [stop] was called first. Throws a
  /// [VocalShiftException] when it fails.
  late final Future<bool> done = _run();

  Future<bool> _run() async {
    if (_stopped) return false;
    final lib = _Native.open();
    final control = lib.alloc(5 * 4).cast<Int32>();
    control[4] = voicePitch;
    _control = control;
    try {
      final result = await _liveInIsolate((
        song: song,
        music: music,
        to: file,
        semitones: semitones,
        formant: formant,
        keepVoice: keepVoice,
        start: start.inMilliseconds,
        control: control.address,
      ));
      if (result == 1) return false;
      if (result != 0) throw VocalShiftException.of(result);
      return _finished = true;
    } finally {
      _from = control[2];
      _to = control[3];
      voicePitch = control[4];
      _control = null;
      lib.free(control.cast());
    }
  }

  /// Stops soon; what is made stays playable.
  void stop() {
    _stopped = true;
    _control?[1] = 1;
  }
}

class VocalShiftException implements Exception {
  const VocalShiftException(this.message);

  /// What the library's [result] means.
  VocalShiftException.of(int result)
    : message = switch (result) {
        -1 => "The song couldn't be read",
        -2 => 'The song is not a 16-bit .wav',
        -4 => 'The song is too short to change',
        _ => "The shifted song couldn't be saved",
      };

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

typedef _LiveJob = ({
  String song,
  String? music,
  String to,
  double semitones,
  double formant,
  bool keepVoice,
  int start,
  int control,
});

/// As [_shiftInIsolate].
Future<int> _liveInIsolate(_LiveJob job) => Isolate.run(() => _live(job));

int _live(_LiveJob job) {
  final lib = _Native.open();
  final song = lib.string(job.song);
  final music = job.music == null
      ? Pointer<Uint8>.fromAddress(0)
      : lib.string(job.music!);
  final to = lib.string(job.to);
  try {
    return lib.shiftLive(
      song,
      music,
      to,
      job.semitones,
      job.formant,
      job.keepVoice ? 1 : 0,
      job.start,
      Pointer<Int32>.fromAddress(job.control),
    );
  } finally {
    lib.free(song.cast());
    lib.free(music.cast());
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
          >('ob_shift_wav'),
      shiftLive = lib
          .lookupFunction<
            Int32 Function(
              Pointer<Uint8>,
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
              Pointer<Uint8>,
              double,
              double,
              int,
              int,
              Pointer<Int32>,
            )
          >('ob_shift_live');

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
  final int Function(
    Pointer<Uint8> song,
    Pointer<Uint8> music,
    Pointer<Uint8> to,
    double semitones,
    double formant,
    int keepVoice,
    int startMs,
    Pointer<Int32> control,
  )
  shiftLive;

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

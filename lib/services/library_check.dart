import 'dart:io';
import 'dart:isolate';

import 'package:path/path.dart' as p;

/// What's wrong with a music file.
enum FileProblem {
  /// It holds another kind of file than its name says.
  wrongType,

  /// It's empty, can't be opened, or holds nothing OffBeat recognizes.
  unreadable,
}

/// One file with a problem; [holds] names what's really in it, e.g. "M4A".
typedef FileCheck = ({String path, FileProblem problem, String? holds});

/// The audio each extension should hold.
const _expected = {
  '.mp3': 'MP3',
  '.m4a': 'M4A',
  '.flac': 'FLAC',
  '.ogg': 'Ogg',
  '.opus': 'Ogg',
  '.wav': 'WAV',
};

/// Checks [paths] in a background isolate and returns only the files with a
/// problem, in the order given.
Future<List<FileCheck>> checkFiles(List<String> paths) =>
    Isolate.run(() => [for (final path in paths) ?checkFile(path)]);

/// The problem with the file at [path], or null when it looks fine.
FileCheck? checkFile(String path) {
  final String? holds;
  try {
    holds = sniffFormat(path);
  } on FileSystemException {
    return (path: path, problem: FileProblem.unreadable, holds: null);
  }
  final expected = _expected[p.extension(path).toLowerCase()];
  if (holds == null) {
    return (path: path, problem: FileProblem.unreadable, holds: null);
  }
  if (expected != null && holds != expected) {
    return (path: path, problem: FileProblem.wrongType, holds: holds);
  }
  return null;
}

/// What the file at [path] really holds, from its first bytes: "MP3",
/// "M4A", "FLAC", "Ogg", "WAV", or another kind like "ZIP" or "JPEG".
/// Null when empty or unknown.
String? sniffFormat(String path) {
  final file = File(path).openSync();
  try {
    var head = file.readSync(12);
    if (head.length < 4) return null;
    // An ID3 tag in front says nothing about the audio after it.
    if (String.fromCharCodes(head, 0, 3) == 'ID3' && head.length >= 10) {
      final size = head[6] << 21 | head[7] << 14 | head[8] << 7 | head[9];
      file.setPositionSync(10 + size);
      head = file.readSync(12);
      if (head.length < 4) return null;
    }
    String text(int from, int to) =>
        head.length < to ? '' : String.fromCharCodes(head, from, to);
    if (text(4, 8) == 'ftyp') return 'M4A';
    if (text(0, 4) == 'fLaC') return 'FLAC';
    if (text(0, 4) == 'OggS') return 'Ogg';
    if (text(0, 4) == 'RIFF' && text(8, 12) == 'WAVE') return 'WAV';
    if (text(0, 4) == 'PK\u0003\u0004') return 'ZIP';
    if (head[0] == 0xFF && head[1] == 0xD8) return 'JPEG';
    if (text(1, 4) == 'PNG') return 'PNG';
    if (text(0, 4) == '%PDF') return 'PDF';
    // MP3 frames may follow some padding; look a little further for one.
    file.setPositionSync(file.positionSync() - head.length);
    final start = file.readSync(4096);
    for (var i = 0; i + 2 < start.length; i++) {
      if (start[i] == 0xFF &&
          start[i + 1] & 0xE0 == 0xE0 &&
          start[i + 1] & 0x06 != 0 && // a layer is set
          start[i + 2] >> 4 != 0xF) {
        return 'MP3';
      }
    }
    return null;
  } finally {
    file.closeSync();
  }
}

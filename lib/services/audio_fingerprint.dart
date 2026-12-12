import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// The same song on two devices, told by its sound rather than its name:
/// a hash of where the audio starts and ends, and how long it is, leaving
/// out the tags (title, cover, lyrics), so a renamed file or edited tags
/// still match. Null when the format isn't one this reads; Sync then
/// matches by name and tags as before.
Future<String?> audioFingerprint(String path) async {
  RandomAccessFile? opened;
  try {
    final file = opened = await File(path).open();
    final length = await file.length();
    final audio = await _audioRange(file, length, path.toLowerCase());
    if (audio == null || audio.$2 <= audio.$1) return null;
    final (start, end) = audio;
    const piece = 64 * 1024;
    Future<List<int>> read(int at, int count) async {
      await file.setPosition(at);
      return file.read(count);
    }

    final head = await read(start, _min(piece, end - start));
    final tail = await read(_max(start, end - piece), _min(piece, end - start));
    final sum = sha1.convert([
      ...head,
      ...tail,
      ...(ByteData(8)..setInt64(0, end - start)).buffer.asUint8List(),
    ]);
    return sum.toString();
  } catch (_) {
    return null;
  } finally {
    await opened?.close();
  }
}

/// [audioFingerprint], remembered while the file keeps its size and time,
/// so a sync after the first one is quick.
Future<String?> cachedFingerprint(String path) async {
  try {
    final stat = await File(path).stat();
    final key = (stat.size, stat.modified.millisecondsSinceEpoch);
    final known = _cache[path];
    if (known != null && known.$1 == key) return known.$2;
    final print = await audioFingerprint(path);
    _cache[path] = (key, print);
    return print;
  } on FileSystemException {
    return null;
  }
}

final _cache = <String, ((int, int), String?)>{};

int _min(int a, int b) => a < b ? a : b;
int _max(int a, int b) => a > b ? a : b;

/// Where the audio is in the file: [start, end).
Future<(int, int)?> _audioRange(
  RandomAccessFile file,
  int length,
  String path,
) async {
  Future<Uint8List> at(int position, int count) async {
    await file.setPosition(position);
    return file.read(count);
  }

  final head = await at(0, 12);
  if (head.length < 12) return null;
  String tag(Uint8List b, int from) => String.fromCharCodes(b, from, from + 4);

  // MP3: ID3v2 in front, ID3v1 ("TAG") and APE behind are tags.
  if (tag(head, 0).startsWith('ID3') || path.endsWith('.mp3')) {
    var start = 0;
    if (tag(head, 0).startsWith('ID3')) {
      final size =
          (head[6] & 0x7f) << 21 |
          (head[7] & 0x7f) << 14 |
          (head[8] & 0x7f) << 7 |
          (head[9] & 0x7f);
      start = 10 + size + ((head[5] & 0x10) != 0 ? 10 : 0);
    }
    var end = length;
    if (length >= 128 && tag(await at(length - 128, 4), 0).startsWith('TAG')) {
      end -= 128;
    }
    return (start, end);
  }

  // MP4 / M4A: the sound is the "mdat" box; tags live in "moov".
  if (tag(head, 4) == 'ftyp') {
    var position = 0;
    while (position + 8 <= length) {
      final box = ByteData.sublistView(await at(position, 16));
      var size = box.getUint32(0);
      final type = String.fromCharCodes(
        box.buffer.asUint8List(box.offsetInBytes + 4, 4),
      );
      var header = 8;
      if (size == 1) {
        size = box.getUint64(8);
        header = 16;
      } else if (size == 0) {
        size = length - position;
      }
      if (size < header) return null;
      if (type == 'mdat') return (position + header, position + size);
      position += size;
    }
    return null;
  }

  // FLAC: metadata blocks (tags, pictures) come before the frames.
  if (tag(head, 0) == 'fLaC') {
    var position = 4;
    while (position + 4 <= length) {
      final block = await at(position, 4);
      final size = block[1] << 16 | block[2] << 8 | block[3];
      position += 4 + size;
      if (block[0] & 0x80 != 0) return (position, length);
    }
    return null;
  }

  // WAV: the "data" chunk; LIST/id3 chunks hold the tags.
  if (tag(head, 0) == 'RIFF' && tag(head, 8) == 'WAVE') {
    var position = 12;
    while (position + 8 <= length) {
      final chunk = await at(position, 8);
      final size = ByteData.sublistView(chunk).getUint32(4, Endian.little);
      if (tag(chunk, 0) == 'data') {
        return (position + 8, _min(position + 8 + size, length));
      }
      position += 8 + size + (size & 1);
    }
    return null;
  }
  return null;
}

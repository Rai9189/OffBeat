part of '../tag_writer.dart';

// WAV: a RIFF file of chunks ("fmt ", "data", ...). Tags live in two
// unofficial places, so OffBeat writes both: a "LIST" chunk of type "INFO"
// (title, artist, album, year, genre, track: what Windows and most phones
// read) and an "id3 " chunk with a whole ID3 tag (cover and lyrics too).
// The "data" chunk with the audio is copied as it is.

typedef _Chunk = ({String id, int start, int size});

/// The chunks of a RIFF/WAVE file, where each one's content starts.
List<_Chunk> _riffChunks(RandomAccessFile file) {
  file.setPositionSync(0);
  final head = file.readSync(12);
  if (head.length < 12 ||
      String.fromCharCodes(head, 0, 4) != 'RIFF' ||
      String.fromCharCodes(head, 8, 12) != 'WAVE') {
    throw const FormatException('Not a WAV file');
  }
  final length = file.lengthSync();
  final chunks = <_Chunk>[];
  var pos = 12;
  while (pos + 8 <= length) {
    file.setPositionSync(pos);
    final header = file.readSync(8);
    final size = ByteData.sublistView(header).getUint32(4, Endian.little);
    final start = pos + 8;
    if (start + size > length) {
      // A last chunk cut short (or a "data" size of 0xFFFFFFFF from a
      // stream): keep what is there.
      chunks.add((
        id: String.fromCharCodes(header, 0, 4),
        start: start,
        size: length - start,
      ));
      break;
    }
    chunks.add((
      id: String.fromCharCodes(header, 0, 4),
      start: start,
      size: size,
    ));
    pos = start + size + size % 2; // chunks are padded to an even size
  }
  return chunks;
}

bool _isId3Chunk(_Chunk c) => c.id == 'id3 ' || c.id == 'ID3 ';

/// The ID3 tag in a WAV's "id3 " chunk, or null when it has none.
Uint8List? _wavTag(String path) {
  final file = File(path).openSync();
  try {
    final chunk = _riffChunks(file).where(_isId3Chunk).firstOrNull;
    if (chunk == null) return null;
    file.setPositionSync(chunk.start);
    return file.readSync(chunk.size);
  } on FormatException {
    return null;
  } finally {
    file.closeSync();
  }
}

/// INFO fields OffBeat edits, by their four-letter ids.
const _infoIds = ['INAM', 'IART', 'IPRD', 'ICRD', 'IGNR', 'ITRK'];

void _writeWavTags(String path, SongTags tags, CoverChange? cover) {
  final bytes = File(path).readAsBytesSync();
  final file = File(path).openSync();
  final List<_Chunk> chunks;
  try {
    chunks = _riffChunks(file);
  } on FormatException {
    throw UnsupportedError(
      "This file isn't really a WAV, so its tags can't be changed.",
    );
  } finally {
    file.closeSync();
  }
  Uint8List content(_Chunk c) =>
      Uint8List.sublistView(bytes, c.start, c.start + c.size);
  bool isInfo(_Chunk c) =>
      c.id == 'LIST' &&
      c.size >= 4 &&
      String.fromCharCodes(bytes, c.start, c.start + 4) == 'INFO';

  final oldId3 = chunks.where(_isId3Chunk).firstOrNull;
  final oldFrames = oldId3 == null
      ? const <_Frame>[]
      : _readTag(content(oldId3)).frames;
  final oldInfo = chunks.where(isInfo).firstOrNull;

  final info = BytesBuilder(copy: false)..add(ascii.encode('INFO'));
  // Fields not edited here (comments, software, ...) stay.
  if (oldInfo != null) {
    final sub = content(oldInfo);
    var pos = 4;
    while (pos + 8 <= sub.length) {
      final id = String.fromCharCodes(sub, pos, pos + 4);
      final size = ByteData.sublistView(sub).getUint32(pos + 4, Endian.little);
      final end = (pos + 8 + size).clamp(0, sub.length);
      if (!_infoIds.contains(id)) {
        _addChunk(info, id, Uint8List.sublistView(sub, pos + 8, end));
      }
      pos = end + size % 2;
    }
  }
  final values = [
    tags.title,
    tags.artist,
    tags.album,
    tags.year?.toString(),
    tags.genre,
    tags.track?.toString(),
  ];
  for (var i = 0; i < _infoIds.length; i++) {
    if (_blankToNull(values[i]) case final value?) {
      _addChunk(info, _infoIds[i], [...utf8.encode(value), 0]);
    }
  }

  final out = BytesBuilder(copy: false)
    ..add(ascii.encode('RIFF'))
    ..add(const [0, 0, 0, 0]) // the size, filled in below
    ..add(ascii.encode('WAVE'));
  for (final chunk in chunks) {
    if (chunk == oldId3 || chunk == oldInfo) continue;
    _addChunk(out, chunk.id, content(chunk));
  }
  _addChunk(out, 'LIST', info.takeBytes());
  _addChunk(out, 'id3 ', _id3Tag(oldFrames, tags, cover));
  final result = out.takeBytes();
  ByteData.sublistView(result).setUint32(4, result.length - 8, Endian.little);

  final temporary = File('$path.tmp');
  try {
    temporary.writeAsBytesSync(result, flush: true);
    temporary.renameSync(path);
  } finally {
    if (temporary.existsSync()) temporary.deleteSync();
  }
}

/// Adds a RIFF chunk: id, little-endian size, content, a pad byte if odd.
void _addChunk(BytesBuilder out, String id, List<int> content) {
  out
    ..add(ascii.encode(id))
    ..add(
      (ByteData(
        4,
      )..setUint32(0, content.length, Endian.little)).buffer.asUint8List(),
    )
    ..add(content);
  if (content.length.isOdd) out.addByte(0);
}

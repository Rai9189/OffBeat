part of '../tag_writer.dart';

// ID3v2 frames in MP3 (and WAV): reading, writing, decoding text.

/// Frames that [writeTags] rewrites. The v2.3 date frames go too, because
/// ID3v2.4 keeps the year in TDRC.
const _editedFrames = {
  'TIT2', 'TIT3', 'TPE1', 'TALB', 'TPE2', 'TCON', 'TDRC', 'TYER', //
  'TDAT', 'TIME', 'TRDA', 'TRCK', 'TPOS', 'USLT',
};

typedef _Frame = ({String id, Uint8List content});

/// Only the ID3v2 tag at the start of the file, not the audio after it.
Uint8List _tagBytes(String path) {
  final file = File(path).openSync();
  try {
    final header = file.readSync(10);
    if (header.length < 10 || String.fromCharCodes(header, 0, 3) != 'ID3') {
      return header;
    }
    return Uint8List.fromList([
      ...header,
      ...file.readSync(_readSyncSafe(header, 6)),
    ]);
  } finally {
    file.closeSync();
  }
}

/// Frames of the ID3v2 tag at the start of [bytes], and where the audio
/// starts after it.
({List<_Frame> frames, int audioStart, bool damaged}) _readTag(
  Uint8List bytes,
) {
  if (bytes.length < 10 ||
      ascii.decode(bytes.sublist(0, 3), allowInvalid: true) != 'ID3') {
    return (frames: const [], audioStart: 0, damaged: false);
  }
  final major = bytes[3];
  final flags = bytes[5];
  final hasFooter = major == 4 && flags & 0x10 != 0;
  final end = (10 + _readSyncSafe(bytes, 6)).clamp(10, bytes.length);
  final audioStart = (end + (hasFooter ? 10 : 0)).clamp(0, bytes.length);

  // ponytail: ID3v2.2 tags and tags with unsynchronisation or an extended
  // header are rare; their frames are dropped instead of decoded.
  if (major < 3 || flags & 0xC0 != 0) {
    return (frames: const [], audioStart: audioStart, damaged: false);
  }

  final frames = <_Frame>[];
  var damaged = false;
  final validId = RegExp(r'^[A-Z0-9]{4}$');
  var pos = 10;
  while (pos + 10 <= end) {
    final id = String.fromCharCodes(bytes, pos, pos + 4);
    if (!validId.hasMatch(id)) break; // padding
    final size = major == 4
        ? _readSyncSafe(bytes, pos + 4)
        : ByteData.sublistView(bytes).getUint32(pos + 4);
    final start = pos + 10;
    if (start + size > end) {
      damaged = true;
      break;
    }
    // Compressed, encrypted or grouped frames can't be copied as they are.
    if (bytes[pos + 9] == 0) {
      frames.add((
        id: id,
        content: Uint8List.sublistView(bytes, start, start + size),
      ));
    }
    pos = start + size;
  }
  return (frames: frames, audioStart: audioStart, damaged: damaged);
}

int _readSyncSafe(Uint8List bytes, int at) =>
    (bytes[at] & 0x7F) << 21 |
    (bytes[at + 1] & 0x7F) << 14 |
    (bytes[at + 2] & 0x7F) << 7 |
    (bytes[at + 3] & 0x7F);

List<int> _syncSafe(int value) => [
  (value >> 21) & 0x7F,
  (value >> 14) & 0x7F,
  (value >> 7) & 0x7F,
  value & 0x7F,
];

String? _blankToNull(String? value) {
  final trimmed = value?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}

/// Text frames are written as UTF-16 with a BOM (encoding 1): every ID3
/// reader understands it, unlike UTF-8, which only ID3v2.4 readers know.
_Frame? _textFrame(String id, String? value) {
  final text = _blankToNull(value);
  if (text == null) return null;
  return (id: id, content: Uint8List.fromList([1, ..._utf16(text)]));
}

const _featuringName = 'FEATURING';

/// The value of a TXXX frame named FEATURING; null for any other frame.
String? _featuring(_Frame frame) {
  if (frame.id != 'TXXX' || frame.content.isEmpty) return null;
  final encoding = frame.content[0];
  final end = _terminator(frame.content, 1, encoding);
  final name = _decode(encoding, Uint8List.sublistView(frame.content, 1, end));
  if (name.toUpperCase() != _featuringName) return null;
  final valueStart = end + (encoding == 1 || encoding == 2 ? 2 : 1);
  if (valueStart > frame.content.length) return '';
  return _decode(encoding, Uint8List.sublistView(frame.content, valueStart));
}

_Frame? _featuringFrame(String? value) {
  final text = _blankToNull(value);
  if (text == null) return null;
  return (
    id: 'TXXX',
    content: Uint8List.fromList([
      1,
      ..._utf16(_featuringName),
      0,
      0,
      ..._utf16(text),
    ]),
  );
}

/// UTF-16 little-endian with a BOM.
List<int> _utf16(String text) => [
  0xFF,
  0xFE,
  for (final unit in text.codeUnits) ...[unit & 0xFF, unit >> 8],
];

Uint8List _lyricsContent(String lyrics) => Uint8List.fromList([
  1,
  ...ascii.encode('eng'),
  ..._utf16(''), 0, 0, // empty description
  ..._utf16(lyrics),
]);

Uint8List _pictureContent(Uint8List image, String mimeType) =>
    Uint8List.fromList([
      0, // Latin-1 description
      ...latin1.encode(mimeType), 0,
      3, // front cover
      0, // empty description
      ...image,
    ]);

/// Decodes text of [encoding] (0 Latin-1, 1 UTF-16 with BOM, 2 UTF-16BE,
/// 3 UTF-8), dropping trailing nulls.
String _decode(int encoding, Uint8List bytes) {
  switch (encoding) {
    case 1 || 2:
      var bigEndian = encoding == 2;
      var start = 0;
      if (bytes.length >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF) {
        bigEndian = true;
        start = 2;
      } else if (bytes.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE) {
        bigEndian = false;
        start = 2;
      }
      final units = [
        for (var i = start; i + 1 < bytes.length; i += 2)
          bigEndian
              ? bytes[i] << 8 | bytes[i + 1]
              : bytes[i + 1] << 8 | bytes[i],
      ];
      return String.fromCharCodes(units).replaceAll(RegExp('\u0000+\$'), '');
    case 3:
      return utf8
          .decode(bytes, allowMalformed: true)
          .replaceAll(RegExp('\u0000+\$'), '');
    default:
      return latin1.decode(bytes).replaceAll(RegExp('\u0000+\$'), '');
  }
}

/// A text frame; several values (ID3v2.4 separates them with nulls) are
/// joined with " / ".
String _decodeText(Uint8List content) {
  if (content.isEmpty) return '';
  return _decode(
    content[0],
    Uint8List.sublistView(content, 1),
  ).split('\u0000').where((value) => value.trim().isNotEmpty).join(' / ');
}

/// Where the null-terminated string starting at [from] ends (index of the
/// terminator), for [encoding].
int _terminator(Uint8List bytes, int from, int encoding) {
  if (encoding == 1 || encoding == 2) {
    for (var i = from; i + 1 < bytes.length; i += 2) {
      if (bytes[i] == 0 && bytes[i + 1] == 0) return i;
    }
  } else {
    final i = bytes.indexOf(0, from);
    if (i >= 0) return i;
  }
  return bytes.length;
}

/// USLT: encoding, language, description, then the lyrics.
String? _decodeLyrics(Uint8List content) {
  if (content.length < 5) return null;
  final encoding = content[0];
  final descriptionEnd = _terminator(content, 4, encoding);
  final textStart = descriptionEnd + (encoding == 1 || encoding == 2 ? 2 : 1);
  if (textStart >= content.length) return null;
  return _blankToNull(
    _decode(encoding, Uint8List.sublistView(content, textStart)),
  );
}

/// APIC: encoding, MIME type, picture type, description, then the image.
({int type, Uint8List bytes})? _decodePicture(Uint8List content) {
  if (content.length < 4) return null;
  final encoding = content[0];
  final mimeEnd = _terminator(content, 1, 0);
  final typeAt = mimeEnd + 1;
  if (typeAt >= content.length) return null;
  final descriptionEnd = _terminator(content, typeAt + 1, encoding);
  final imageStart = descriptionEnd + (encoding == 1 || encoding == 2 ? 2 : 1);
  if (imageStart >= content.length) return null;
  return (
    type: content[typeAt],
    bytes: Uint8List.sublistView(content, imageStart),
  );
}

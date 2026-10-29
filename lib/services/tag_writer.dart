import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// The editable tags of one MP3 file, plus file details shown next to them.
class SongTags {
  const SongTags({
    this.title,
    this.version,
    this.artist,
    this.album,
    this.albumArtist,
    this.genre,
    this.year,
    this.track,
    this.disc,
    this.lyrics,
  });

  final String? title;

  /// Which take of the song this is, e.g. "Remix" or "Sped up" (TIT3).
  final String? version;

  final String? artist;
  final String? album;
  final String? albumArtist;
  final String? genre;
  final int? year;
  final int? track;
  final int? disc;

  /// Lyrics stored inside the file (plain text or LRC).
  final String? lyrics;
}

/// A new cover for [writeTags]: an image, or none to remove the cover.
class CoverChange {
  const CoverChange.image(Uint8List this.bytes, String this.mimeType);
  const CoverChange.remove() : bytes = null, mimeType = null;

  final Uint8List? bytes;
  final String? mimeType;
}

/// Reads the tags of the MP3 file at [path].
///
/// The ID3 frames are read here instead of with audio_metadata_reader,
/// which swaps the artist and album artist and misreads big-endian UTF-16.
SongTags readTags(String path) {
  final frames = _readTag(_tagBytes(path)).frames;
  String? text(String id) {
    final frame = frames.where((f) => f.id == id).firstOrNull;
    return frame == null ? null : _blankToNull(_decodeText(frame.content));
  }

  int? number(String? value) =>
      int.tryParse(RegExp(r'\d+').firstMatch(value ?? '')?[0] ?? '');

  final lyricsFrame = frames.where((f) => f.id == 'USLT').firstOrNull;

  return SongTags(
    title: text('TIT2'),
    version: text('TIT3'),
    artist: text('TPE1'),
    album: text('TALB'),
    albumArtist: text('TPE2'),
    genre: text('TCON'),
    year: number(text('TDRC') ?? text('TYER')),
    track: number(text('TRCK')),
    disc: number(text('TPOS')),
    lyrics: lyricsFrame == null ? null : _decodeLyrics(lyricsFrame.content),
  );
}

/// The cover image inside the MP3 file at [path], or null when it has none.
Uint8List? readCover(String path) {
  final frames = _readTag(_tagBytes(path)).frames;
  final pictures = [
    for (final frame in frames)
      if (frame.id == 'APIC') ?_decodePicture(frame.content),
  ];
  if (pictures.isEmpty) return null;
  // Picture type 3 is the front cover.
  return (pictures.where((p) => p.type == 3).firstOrNull ?? pictures.first)
      .bytes;
}

/// Writes [tags] into the MP3 file at [path] as an ID3v2.4 tag, so every
/// music app sees the change. [cover] replaces or removes the cover; null
/// keeps it. Every other frame (comments, composer, ...) is kept as it is.
///
/// The new file is written next to the old one and then renamed over it,
/// so a failure never leaves a half-written song.
void writeTags(String path, SongTags tags, {CoverChange? cover}) {
  final file = File(path);
  final bytes = file.readAsBytesSync();
  final old = _readTag(bytes);

  final frames = [
    for (final frame in old.frames)
      if (!_editedFrames.contains(frame.id) &&
          !(cover != null && frame.id == 'APIC'))
        frame,
    ?_textFrame('TIT2', tags.title),
    ?_textFrame('TIT3', tags.version),
    ?_textFrame('TPE1', tags.artist),
    ?_textFrame('TALB', tags.album),
    ?_textFrame('TPE2', tags.albumArtist),
    ?_textFrame('TCON', tags.genre),
    ?_textFrame('TDRC', tags.year?.toString()),
    ?_textFrame('TRCK', tags.track?.toString()),
    ?_textFrame('TPOS', tags.disc?.toString()),
    if (_blankToNull(tags.lyrics) case final lyrics?)
      (id: 'USLT', content: _lyricsContent(lyrics)),
    if (cover?.bytes case final image?)
      (id: 'APIC', content: _pictureContent(image, cover!.mimeType!)),
  ];

  final body = BytesBuilder(copy: false);
  for (final frame in frames) {
    body
      ..add(ascii.encode(frame.id))
      ..add(_syncSafe(frame.content.length))
      ..add(const [0, 0])
      ..add(frame.content);
  }
  final out = BytesBuilder(copy: false)
    ..add(ascii.encode('ID3'))
    ..add(const [4, 0, 0])
    ..add(_syncSafe(body.length))
    ..add(body.takeBytes())
    ..add(Uint8List.sublistView(bytes, old.audioStart));

  final temporary = File('$path.tmp');
  try {
    temporary.writeAsBytesSync(out.takeBytes(), flush: true);
    temporary.renameSync(path);
  } finally {
    if (temporary.existsSync()) temporary.deleteSync();
  }
}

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
({List<_Frame> frames, int audioStart}) _readTag(Uint8List bytes) {
  if (bytes.length < 10 ||
      ascii.decode(bytes.sublist(0, 3), allowInvalid: true) != 'ID3') {
    return (frames: const [], audioStart: 0);
  }
  final major = bytes[3];
  final flags = bytes[5];
  final hasFooter = major == 4 && flags & 0x10 != 0;
  final end = (10 + _readSyncSafe(bytes, 6)).clamp(10, bytes.length);
  final audioStart = (end + (hasFooter ? 10 : 0)).clamp(0, bytes.length);

  // ponytail: ID3v2.2 tags and tags with unsynchronisation or an extended
  // header are rare; their frames are dropped instead of decoded.
  if (major < 3 || flags & 0xC0 != 0) {
    return (frames: const [], audioStart: audioStart);
  }

  final frames = <_Frame>[];
  final validId = RegExp(r'^[A-Z0-9]{4}$');
  var pos = 10;
  while (pos + 10 <= end) {
    final id = String.fromCharCodes(bytes, pos, pos + 4);
    if (!validId.hasMatch(id)) break; // padding
    final size = major == 4
        ? _readSyncSafe(bytes, pos + 4)
        : ByteData.sublistView(bytes).getUint32(pos + 4);
    final start = pos + 10;
    if (start + size > end) break;
    // Compressed, encrypted or grouped frames can't be copied as they are.
    if (bytes[pos + 9] == 0) {
      frames.add((
        id: id,
        content: Uint8List.sublistView(bytes, start, start + size),
      ));
    }
    pos = start + size;
  }
  return (frames: frames, audioStart: audioStart);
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

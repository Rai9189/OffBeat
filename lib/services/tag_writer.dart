import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';

/// Music files OffBeat lists and plays.
const audioExtensions = {'.mp3', '.flac', '.m4a', '.ogg', '.opus', '.wav'};

bool isAudioFile(String path) {
  final dot = path.lastIndexOf('.');
  return dot >= 0 &&
      audioExtensions.contains(path.substring(dot).toLowerCase());
}

/// Formats whose tags can be changed. The rest (Ogg, Opus) are read only;
/// their lyrics go into an .lrc file beside them.
bool canWriteTags(String path) {
  final lower = path.toLowerCase();
  return lower.endsWith('.mp3') ||
      lower.endsWith('.flac') ||
      lower.endsWith('.m4a') ||
      lower.endsWith('.wav');
}

bool _isMp3(String path) => path.toLowerCase().endsWith('.mp3');

bool _isWav(String path) => path.toLowerCase().endsWith('.wav');

/// The ID3 tag OffBeat reads itself: in front of an MP3, or in a WAV's
/// "id3 " chunk. Null for other files, read with audio_metadata_reader.
Uint8List? _ownTag(String path) => _isMp3(path)
    ? _tagBytes(path)
    : _isWav(path)
    ? _wavTag(path)
    : null;

/// Whether the ".mp3" at [path] really holds M4A audio (behind any ID3
/// tag), as some downloaders save it. Players cope; tag writers don't.
bool isM4aNamedMp3(String path) {
  if (!_isMp3(path)) return false;
  final file = File(path).openSync();
  try {
    final header = file.readSync(10);
    if (header.length == 10 && String.fromCharCodes(header, 0, 3) == 'ID3') {
      file.setPositionSync(
        10 + (header[6] << 21 | header[7] << 14 | header[8] << 7 | header[9]),
      );
    } else {
      file.setPositionSync(0);
    }
    final box = file.readSync(8);
    return box.length == 8 && String.fromCharCodes(box, 4, 8) == 'ftyp';
  } finally {
    file.closeSync();
  }
}

/// The editable tags of one MP3 file, plus file details shown next to them.
class SongTags {
  const SongTags({
    this.title,
    this.version,
    this.artist,
    this.featuring,
    this.album,
    this.albumArtist,
    this.genre,
    this.year,
    this.track,
    this.disc,
    this.lyrics,
    this.damaged = false,
  });

  final String? title;

  /// Which take of the song this is, e.g. "Remix" or "Sped up" (TIT3).
  final String? version;

  final String? artist;

  /// Who sings along with the artist ("ft."). MP3 only, in a TXXX frame
  /// named FEATURING: ID3 has no frame of its own for it.
  final String? featuring;

  final String? album;
  final String? albumArtist;
  final String? genre;
  final int? year;
  final int? track;
  final int? disc;

  /// Lyrics stored inside the file (plain text or LRC).
  final String? lyrics;

  /// The ID3 tag is broken (a frame runs past its end): what was read before
  /// that is kept, but other readers mustn't fill in the rest, as they read
  /// past the break and come back with garbage like "helloTXXX".
  final bool damaged;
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
  final own = _ownTag(path);
  if (own == null) return _readOtherTags(path);
  final (:frames, :damaged, audioStart: _) = _readTag(own);
  String? text(String id) {
    final frame = frames.where((f) => f.id == id).firstOrNull;
    return frame == null ? null : _blankToNull(_decodeText(frame.content));
  }

  int? number(String? value) =>
      int.tryParse(RegExp(r'\d+').firstMatch(value ?? '')?[0] ?? '');

  final lyricsFrame = frames.where((f) => f.id == 'USLT').firstOrNull;
  final featuring = frames.map(_featuring).whereType<String>().firstOrNull;

  return SongTags(
    title: text('TIT2'),
    version: text('TIT3'),
    artist: text('TPE1'),
    featuring: _blankToNull(featuring),
    album: text('TALB'),
    albumArtist: text('TPE2'),
    genre: text('TCON'),
    year: number(text('TDRC') ?? text('TYER')),
    track: number(text('TRCK')),
    disc: number(text('TPOS')),
    lyrics: lyricsFrame == null ? null : _decodeLyrics(lyricsFrame.content),
    damaged: damaged,
  );
}

/// The cover image inside the MP3 file at [path], or null when it has none.
Uint8List? readCover(String path) {
  final own = _ownTag(path);
  if (own == null) {
    final pictures = readMetadata(File(path), getImage: true).pictures;
    if (pictures.isEmpty) return null;
    return (pictures
                .where((p) => p.pictureType == PictureType.coverFront)
                .firstOrNull ??
            pictures.first)
        .bytes;
  }
  final frames = _readTag(own).frames;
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
  if (_isWav(path)) return _writeWavTags(path, tags, cover);
  if (!_isMp3(path)) return _writeOtherTags(path, tags, cover);
  final file = File(path);
  final bytes = file.readAsBytesSync();
  final old = _readTag(bytes);
  // Downloaders often save M4A or Opus as ".mp3"; an ID3 tag in front of
  // those makes players take them for MP3 and fail. Real MP3 audio starts
  // with an MPEG frame sync.
  final a = old.audioStart;
  if (bytes.length < a + 2 || bytes[a] != 0xFF || bytes[a + 1] & 0xE0 != 0xE0) {
    throw UnsupportedError(
      "This file isn't really an MP3, so its tags can't be changed. "
      'Convert it to a real MP3 first.',
    );
  }

  final out = BytesBuilder(copy: false)
    ..add(_id3Tag(old.frames, tags, cover))
    ..add(Uint8List.sublistView(bytes, old.audioStart));

  final temporary = File('$path.tmp');
  try {
    temporary.writeAsBytesSync(out.takeBytes(), flush: true);
    temporary.renameSync(path);
  } finally {
    if (temporary.existsSync()) temporary.deleteSync();
  }
}

/// A whole ID3v2.4 tag: [oldFrames] that aren't edited here, then [tags]
/// and the [cover] change.
Uint8List _id3Tag(List<_Frame> oldFrames, SongTags tags, CoverChange? cover) {
  final frames = [
    for (final frame in oldFrames)
      if (!_editedFrames.contains(frame.id) &&
          _featuring(frame) == null &&
          !(cover != null && frame.id == 'APIC'))
        frame,
    ?_textFrame('TIT2', tags.title),
    ?_textFrame('TIT3', tags.version),
    ?_textFrame('TPE1', tags.artist),
    ?_featuringFrame(tags.featuring),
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
  return (BytesBuilder(copy: false)
        ..add(ascii.encode('ID3'))
        ..add(const [4, 0, 0])
        ..add(_syncSafe(body.length))
        ..add(body.takeBytes()))
      .takeBytes();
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

/// FLAC, M4A, OGG, WAV, ...: read with audio_metadata_reader.
SongTags _readOtherTags(String path) {
  final tags = readMetadata(File(path));
  final lower = path.toLowerCase();
  final mp4 = lower.endsWith('.m4a') || lower.endsWith('.mp4');
  final freeform = mp4 ? readMp4Freeform(path) : const <String, String>{};
  // The common reader has no version; FLAC keeps it in a VERSION comment.
  final version = mp4
      ? freeform[_subtitleName]
      : switch (readAllMetadata(File(path), getImage: false)) {
          VorbisMetadata vorbis => vorbis.version.firstOrNull,
          _ => null,
        };
  return SongTags(
    title: _blankToNull(tags.title),
    version: _blankToNull(version),
    artist: _blankToNull(tags.artist),
    featuring: _blankToNull(freeform[_featuringName]),
    album: _blankToNull(tags.album),
    albumArtist: _blankToNull(tags.albumArtist),
    genre: _blankToNull(tags.genres.firstOrNull),
    year: tags.year?.year,
    track: tags.trackNumber,
    disc: tags.discNumber,
    lyrics: _blankToNull(tags.lyrics),
  );
}

/// FLAC (Vorbis comments) and M4A tags, written by audio_metadata_reader
/// to a new file that replaces the old one. Fields not edited here stay.
void _writeOtherTags(String path, SongTags tags, CoverChange? cover) {
  if (!canWriteTags(path)) {
    throw UnsupportedError("Tags of this kind of file can't be changed");
  }
  final lower = path.toLowerCase();
  if (lower.endsWith('.m4a') || lower.endsWith('.mp4')) {
    if (prepareMp4(File(path).readAsBytesSync()) case final ready?) {
      // Through a new file, so a failure never leaves a half-written song.
      final temporary = File('$path.tmp');
      try {
        temporary.writeAsBytesSync(ready, flush: true);
        temporary.renameSync(path);
      } finally {
        if (temporary.existsSync()) temporary.deleteSync();
      }
    }
  }
  List<T> list<T>(T? value) => value == null ? [] : [value];
  final picture = cover?.bytes == null
      ? null
      : Picture(cover!.bytes!, cover.mimeType!, PictureType.coverFront);

  updateMetadata(File(path), (metadata) {
    switch (metadata) {
      case VorbisMetadata vorbis:
        vorbis
          ..title = list(_blankToNull(tags.title))
          ..version = list(_blankToNull(tags.version))
          ..artist = list(_blankToNull(tags.artist))
          ..album = list(_blankToNull(tags.album))
          ..albumArtist = list(_blankToNull(tags.albumArtist))
          ..genres = list(_blankToNull(tags.genre))
          ..date = list(tags.year == null ? null : DateTime(tags.year!))
          ..trackNumber = list(tags.track)
          ..discNumber = tags.disc
          ..lyric = _blankToNull(tags.lyrics);
        if (cover != null) vorbis.pictures = list(picture);
      case Mp4Metadata mp4:
        mp4
          ..title = _blankToNull(tags.title)
          ..artist = _blankToNull(tags.artist)
          ..album = _blankToNull(tags.album)
          ..genre = _blankToNull(tags.genre)
          ..year = tags.year == null ? null : DateTime(tags.year!)
          ..trackNumber = tags.track
          ..discNumber = tags.disc
          ..lyrics = _blankToNull(tags.lyrics);
        if (cover != null) mp4.picture = picture;
      default:
        throw UnsupportedError("Tags of this kind of file can't be changed");
    }
  });
  // The writer above has no place for these; iTunes-style free-form items
  // (`----`) hold them, as other taggers do.
  if (lower.endsWith('.m4a') || lower.endsWith('.mp4')) {
    final updated = setMp4Freeform(File(path).readAsBytesSync(), {
      _subtitleName: tags.version,
      _featuringName: tags.featuring,
    });
    final temporary = File('$path.tmp');
    try {
      temporary.writeAsBytesSync(updated, flush: true);
      temporary.renameSync(path);
    } finally {
      if (temporary.existsSync()) temporary.deleteSync();
    }
  }
}

/// The free-form item iTunes and other taggers keep the version in (ID3's
/// TIT3 maps to it).
const _subtitleName = 'SUBTITLE';
const _mp4Mean = 'com.apple.iTunes';

/// [bytes], an M4A, with its free-form (`----`) tag items named in
/// [values] set to them: replaced, added, or taken out when null or blank.
/// Other items stay. The tag list (`ilst`) and the boxes around it grow or
/// shrink, and when the audio comes after them its offsets move along.
Uint8List setMp4Freeform(Uint8List bytes, Map<String, String?> values) {
  final ready = prepareMp4(bytes) ?? bytes;
  final data = ByteData.sublistView(ready);
  ({int start, int end})? moov;
  int? mdat;
  var at = 0;
  while (at + 8 <= ready.length) {
    final size = data.getUint32(at);
    if (size < 8 || at + size > ready.length) {
      throw const FormatException('Malformed MP4 file');
    }
    final type = String.fromCharCodes(ready, at + 4, at + 8);
    if (type == 'moov') moov ??= (start: at, end: at + size);
    if (type == 'mdat') mdat ??= at;
    at += size;
  }
  if (moov == null) throw const FormatException('MP4 file without moov');
  final udta = _child(ready, moov.start, moov.end, 'udta');
  final meta = udta == null
      ? null
      : _child(ready, udta.start, udta.end, 'meta');
  final ilst = meta == null
      ? null
      : _child(ready, meta.start + _metaSkip(ready, meta), meta.end, 'ilst');
  if (udta == null || meta == null || ilst == null) {
    throw const FormatException('MP4 file without a tag list');
  }

  final names = {for (final name in values.keys) name.toUpperCase()};
  final items = BytesBuilder(copy: false);
  var item = ilst.start + 8;
  while (item + 8 <= ilst.end) {
    final size = data.getUint32(item);
    if (size < 8 || item + size > ilst.end) break;
    final freeform = _freeformItem(ready, item, item + size);
    if (freeform == null || !names.contains(freeform.name.toUpperCase())) {
      items.add(Uint8List.sublistView(ready, item, item + size));
    }
    item += size;
  }
  for (final MapEntry(key: name, value: value) in values.entries) {
    final text = _blankToNull(value);
    if (text == null) continue;
    items.add(
      _box('----', [
        ..._box('mean', [0, 0, 0, 0, ...utf8.encode(_mp4Mean)]),
        ..._box('name', [0, 0, 0, 0, ...utf8.encode(name)]),
        // Type 1: UTF-8 text; then an empty locale.
        ..._box('data', [0, 0, 0, 1, 0, 0, 0, 0, ...utf8.encode(text)]),
      ]),
    );
  }
  final list = _box('ilst', items.takeBytes());
  final delta = list.length - (ilst.end - ilst.start);
  final result = Uint8List.fromList([
    ...Uint8List.sublistView(ready, 0, ilst.start),
    ...list,
    ...Uint8List.sublistView(ready, ilst.end),
  ]);
  final view = ByteData.sublistView(result);
  for (final box in [moov, udta, meta]) {
    view.setUint32(box.start, box.end - box.start + delta);
  }
  if (mdat != null && moov.start < mdat && delta != 0) {
    _shiftChunkOffsets(result, moov.start, moov.end + delta, delta);
  }
  return result;
}

/// The name and text of an iTunes free-form item (`----`) from [start] to
/// [end]; null for any other item.
({String name, String value})? _freeformItem(Uint8List b, int start, int end) {
  if (String.fromCharCodes(b, start + 4, start + 8) != '----') return null;
  String? text(String type, int skip) {
    final box = _child(b, start, end, type);
    if (box == null || box.start + 8 + skip > box.end) return null;
    return utf8.decode(
      Uint8List.sublistView(b, box.start + 8 + skip, box.end),
      allowMalformed: true,
    );
  }

  final mean = text('mean', 4);
  final name = text('name', 4);
  if (mean != _mp4Mean || name == null) return null;
  return (name: name, value: text('data', 8) ?? '');
}

/// The free-form items of the M4A at [path], by name in capitals. Reads
/// only the `moov` box, not the audio.
Map<String, String> readMp4Freeform(String path) {
  final file = File(path).openSync();
  try {
    final length = file.lengthSync();
    var at = 0;
    while (at + 8 <= length) {
      file.setPositionSync(at);
      final header = file.readSync(16);
      if (header.length < 8) break;
      final head = ByteData.sublistView(header);
      var size = head.getUint32(0);
      if (size == 1 && header.length == 16) size = head.getUint64(8);
      if (size == 0) size = length - at;
      if (size < 8) break;
      if (String.fromCharCodes(header, 4, 8) == 'moov') {
        file.setPositionSync(at);
        final moov = file.readSync(size);
        final udta = _child(moov, 0, moov.length, 'udta');
        final meta = udta == null
            ? null
            : _child(moov, udta.start, udta.end, 'meta');
        final ilst = meta == null
            ? null
            : _child(
                moov,
                meta.start + _metaSkip(moov, meta),
                meta.end,
                'ilst',
              );
        if (ilst == null) return const {};
        final data = ByteData.sublistView(moov);
        final found = <String, String>{};
        var item = ilst.start + 8;
        while (item + 8 <= ilst.end) {
          final itemSize = data.getUint32(item);
          if (itemSize < 8 || item + itemSize > ilst.end) break;
          if (_freeformItem(moov, item, item + itemSize) case final f?) {
            found[f.name.toUpperCase()] = f.value;
          }
          item += itemSize;
        }
        return found;
      }
      at += size;
    }
    return const {};
  } catch (_) {
    return const {};
  } finally {
    file.closeSync();
  }
}

/// Readies an M4A for audio_metadata_reader's writer, which only fills in
/// a tag list (`ilst`) that is already there and only reads 32-bit box
/// sizes. Gives `moov` an empty tag list when it has none, and rewrites
/// 64-bit and run-to-the-end box sizes, keeping every byte where it was.
/// Returns null when [bytes] needed nothing.
Uint8List? prepareMp4(Uint8List bytes) {
  final out = Uint8List.fromList(bytes);
  final data = ByteData.sublistView(out);
  var changed = false;
  ({int start, int end})? moov;
  int? mdat;
  var at = 0;
  while (at + 8 <= out.length) {
    var size = data.getUint32(at);
    final type = String.fromCharCodes(out, at + 4, at + 8);
    if (size == 1) {
      // A 16-byte header: an empty 8-byte `free` box, then an ordinary
      // 8-byte header for the rest.
      final big = data.getUint64(at + 8);
      if (big - 8 > 0xFFFFFFFF) {
        throw UnsupportedError('This file is too big to change its tags');
      }
      data
        ..setUint32(at, 8)
        ..setUint32(at + 8, big - 8);
      out
        ..setAll(at + 4, 'free'.codeUnits)
        ..setAll(at + 12, type.codeUnits);
      changed = true;
      at += 8;
      size = big - 8;
    } else if (size == 0) {
      size = out.length - at;
      data.setUint32(at, size);
      changed = true;
    }
    if (size < 8 || at + size > out.length) {
      throw const FormatException('Malformed MP4 file');
    }
    if (type == 'moov') moov ??= (start: at, end: at + size);
    if (type == 'mdat') mdat ??= at;
    at += size;
  }
  if (moov == null) return changed ? out : null;

  // Android's muxer leaves a QuickTime-style `meta` (handler `mdta`) right
  // in `moov`, holding only its version number. The writer would fill its
  // tag list too, and every tag would show twice; it goes.
  final android = _child(out, moov.start, moov.end, 'meta');
  final drop = android != null && _handler(out, android) == 'mdta'
      ? android
      : null;

  final udta = _child(out, moov.start, moov.end, 'udta');
  final meta = udta == null ? null : _child(out, udta.start, udta.end, 'meta');
  final hasList =
      meta != null &&
      _child(out, meta.start + _metaSkip(out, meta), meta.end, 'ilst') != null;
  if (hasList && drop == null) return changed ? out : null;

  // An empty tag list in an iTunes-style `meta`, into `udta` (made when
  // missing) at the end of `moov`.
  final metaBox = _box('meta', [
    0, 0, 0, 0, // version and flags
    ..._box('hdlr', [
      0, 0, 0, 0, 0, 0, 0, 0, //
      ...'mdirappl'.codeUnits,
      0, 0, 0, 0, 0, 0, 0, 0, 0,
    ]),
    ..._box('ilst', const []),
  ]);
  final insert = hasList
      ? Uint8List(0)
      : udta == null
      ? _box('udta', metaBox)
      : metaBox;
  final edits =
      [
          if (drop != null)
            (at: drop.start, remove: drop.end - drop.start, add: Uint8List(0)),
          if (!hasList)
            (at: udta == null ? moov.end : udta.end, remove: 0, add: insert),
        ]
        // At the same spot (an empty udta right before Android's meta), the
        // insert goes first; after the removal its spot would be behind us.
        ..sort(
          (x, y) => x.at != y.at
              ? x.at.compareTo(y.at)
              : x.remove.compareTo(y.remove),
        );
  final builder = BytesBuilder(copy: false);
  var from = 0;
  for (final edit in edits) {
    builder
      ..add(out.sublist(from, edit.at))
      ..add(edit.add);
    from = edit.at + edit.remove;
  }
  builder.add(out.sublist(from));
  final result = builder.takeBytes();
  final delta = result.length - out.length;

  final view = ByteData.sublistView(result);
  view.setUint32(moov.start, moov.end - moov.start + delta);
  if (udta != null && insert.isNotEmpty) {
    final dropped = drop != null && drop.end <= udta.start;
    view.setUint32(
      udta.start - (dropped ? drop.end - drop.start : 0),
      udta.end - udta.start + insert.length,
    );
  }
  // The audio after a resized `moov` moved; so do the offsets pointing at
  // it.
  if (mdat != null && moov.start < mdat) {
    _shiftChunkOffsets(result, moov.start, moov.end + delta, delta);
  }
  return result;
}

/// The handler type of a `meta` box, e.g. `mdir` or `mdta`.
String? _handler(Uint8List b, ({int start, int end}) meta) {
  final hdlr = meta.start + 8 + _metaSkip(b, meta);
  if (hdlr + 20 > meta.end ||
      String.fromCharCodes(b, hdlr + 4, hdlr + 8) != 'hdlr') {
    return null;
  }
  return String.fromCharCodes(b, hdlr + 16, hdlr + 20);
}

Uint8List _box(String type, List<int> body) {
  final size = 8 + body.length;
  return Uint8List.fromList([
    size >> 24 & 0xFF,
    size >> 16 & 0xFF,
    size >> 8 & 0xFF,
    size & 0xFF,
    ...type.codeUnits,
    ...body,
  ]);
}

/// The first [type] box directly inside the box at [start] (header
/// included) that ends at [end].
({int start, int end})? _child(Uint8List b, int start, int end, String type) {
  final data = ByteData.sublistView(b);
  var at = start + 8;
  while (at + 8 <= end) {
    final size = data.getUint32(at);
    if (size < 8 || at + size > end) return null;
    if (String.fromCharCodes(b, at + 4, at + 8) == type) {
      return (start: at, end: at + size);
    }
    at += size;
  }
  return null;
}

/// Bytes before the children of a `meta` box: 4 for the usual version and
/// flags, none in the QuickTime style.
int _metaSkip(Uint8List b, ({int start, int end}) meta) =>
    ByteData.sublistView(b).getUint32(meta.start + 8) == 0 ? 4 : 0;

/// Adds [by] to every chunk offset (`stco`, `co64`) in the `moov` box at
/// [start] ending at [end].
void _shiftChunkOffsets(Uint8List b, int start, int end, int by) {
  final data = ByteData.sublistView(b);
  void walk(int from, int to) {
    var at = from;
    while (at + 8 <= to) {
      final size = data.getUint32(at);
      if (size < 8 || at + size > to) return;
      final type = String.fromCharCodes(b, at + 4, at + 8);
      if (const {'trak', 'mdia', 'minf', 'stbl'}.contains(type)) {
        walk(at + 8, at + size);
      } else if (type == 'stco' || type == 'co64') {
        final count = data.getUint32(at + 12);
        final wide = type == 'co64';
        for (var i = 0; i < count; i++) {
          final entry = at + 16 + i * (wide ? 8 : 4);
          if (wide) {
            data.setUint64(entry, data.getUint64(entry) + by);
          } else {
            data.setUint32(entry, data.getUint32(entry) + by);
          }
        }
      }
      at += size;
    }
  }

  walk(start + 8, end);
}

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

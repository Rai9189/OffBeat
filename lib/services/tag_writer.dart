import 'dart:convert';
import 'dart:io';
import 'dart:math' show min;
import 'dart:typed_data';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';

part 'tag_writer/id3.dart';
part 'tag_writer/other_formats.dart';
part 'tag_writer/mp4.dart';
part 'tag_writer/wav.dart';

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

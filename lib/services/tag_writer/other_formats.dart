part of '../tag_writer.dart';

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

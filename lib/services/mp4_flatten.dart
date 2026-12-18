import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Fragmented MP4 (what YouTube sends as DASH audio, kept as .m4a when
/// there is no ffmpeg) to a plain one. A fragmented file lists no samples
/// up front: they sit in `moof`/`mdat` pieces. mpv plays that, but Windows'
/// Media Foundation, which decodes songs for karaoke and tidies downloads,
/// reads the empty list and finds no audio.
///
/// The samples are copied as they are into one `mdat`, listed in the usual
/// tables: nothing is decoded, so the sound is the same. Returns null when
/// [bytes] is not a fragmented MP4, or not one this can read (one track).
Uint8List? flattenMp4(Uint8List bytes) {
  final top = _children(bytes, 0, bytes.length);
  final moovBox = _find(top, 'moov');
  if (moovBox == null || !top.any((b) => b.type == 'moof')) return null;
  final moov = _Tree.parse(bytes, moovBox);
  final trak = moov.child('trak');
  final trex = moov.child('mvex')?.child('trex');
  if (trak == null || moov.all('trak').length != 1) return null;
  final tkhd = trak.child('tkhd')!.data;
  final trackId = _u32(tkhd, _versionShift(tkhd, 12));

  // trex: defaults for every fragment.
  var defaultDuration = 0, defaultSize = 0;
  if (trex != null) {
    defaultDuration = _u32(trex.data, 12);
    defaultSize = _u32(trex.data, 16);
  }

  final sizes = <int>[];
  final durations = <int>[];
  final samples = BytesBuilder(copy: false);
  for (final moof in top.where((b) => b.type == 'moof')) {
    for (final traf in _children(bytes, moof.body, moof.end)) {
      if (traf.type != 'traf') continue;
      final parts = _children(bytes, traf.body, traf.end);
      final tfhd = _find(parts, 'tfhd');
      if (tfhd == null) return null;
      var at = tfhd.body;
      final flags = _u32(bytes, at) & 0xffffff;
      if (_u32(bytes, at + 4) != trackId) continue;
      at += 8;
      // Without an offset of its own, data counts from the `moof` (for
      // the first track fragment, which is the only one here).
      var base = moof.start;
      if (flags & 0x1 != 0) {
        base = _u64(bytes, at);
        at += 8;
      }
      if (flags & 0x2 != 0) at += 4;
      var duration = defaultDuration, size = defaultSize;
      if (flags & 0x8 != 0) {
        duration = _u32(bytes, at);
        at += 4;
      }
      if (flags & 0x10 != 0) size = _u32(bytes, at);

      var next = base; // Where a run without its own offset starts.
      for (final trun in parts.where((b) => b.type == 'trun')) {
        var at = trun.body;
        final flags = _u32(bytes, at) & 0xffffff;
        final count = _u32(bytes, at + 4);
        at += 8;
        var data = next;
        if (flags & 0x1 != 0) {
          data = base + _i32(bytes, at);
          at += 4;
        }
        if (flags & 0x4 != 0) at += 4;
        // A count larger than the box can hold is a broken file.
        final perSample = [
          0x100,
          0x200,
          0x400,
          0x800,
        ].where((bit) => flags & bit != 0).length;
        if (at + count * perSample * 4 > trun.end) return null;
        for (var i = 0; i < count; i++) {
          var d = duration, s = size;
          if (flags & 0x100 != 0) {
            d = _u32(bytes, at);
            at += 4;
          }
          if (flags & 0x200 != 0) {
            s = _u32(bytes, at);
            at += 4;
          }
          if (flags & 0x400 != 0) at += 4;
          if (flags & 0x800 != 0) at += 4;
          if (data < 0 || data + s > bytes.length) return null;
          samples.add(Uint8List.sublistView(bytes, data, data + s));
          sizes.add(s);
          durations.add(d);
          data += s;
        }
        next = data;
      }
    }
  }
  if (sizes.isEmpty) return null;

  // The tables for the samples: their sizes, their durations (runs of the
  // same), and all of them in one chunk.
  final stbl = trak.child('mdia')!.child('minf')!.child('stbl')!;
  final stts = BytesBuilder()..add(_u32Bytes(0));
  final runs = <(int, int)>[];
  for (final d in durations) {
    if (runs.isNotEmpty && runs.last.$2 == d) {
      runs.last = (runs.last.$1 + 1, d);
    } else {
      runs.add((1, d));
    }
  }
  stts.add(_u32Bytes(runs.length));
  for (final (count, d) in runs) {
    stts
      ..add(_u32Bytes(count))
      ..add(_u32Bytes(d));
  }
  final stsz = BytesBuilder()
    ..add(_u32Bytes(0))
    ..add(_u32Bytes(0))
    ..add(_u32Bytes(sizes.length));
  for (final s in sizes) {
    stsz.add(_u32Bytes(s));
  }
  final stsc = BytesBuilder()
    ..add(_u32Bytes(0))
    ..add(_u32Bytes(1))
    ..add(_u32Bytes(1))
    ..add(_u32Bytes(sizes.length))
    ..add(_u32Bytes(1));
  final stco = _Tree('stco', Uint8List(12)); // Offset filled in below.
  stbl.children
    ..removeWhere(
      (b) => const {
        'stts',
        'stsc',
        'stsz',
        'stz2',
        'stco',
        'co64',
        'stss',
        'ctts',
        'sgpd',
        'sbgp',
      }.contains(b.type),
    )
    ..addAll([
      _Tree('stts', stts.takeBytes()),
      _Tree('stsc', stsc.takeBytes()),
      _Tree('stsz', stsz.takeBytes()),
      stco,
    ]);
  moov.children.removeWhere((b) => b.type == 'mvex');
  // The edit list of a fragmented file may say "0 long"; without it the
  // track simply plays from its start.
  trak.children.removeWhere((b) => b.type == 'edts');

  // Durations: the track's in its own time scale, the movie's in its own.
  final mdhd = trak.child('mdia')!.child('mdhd')!;
  final mvhd = moov.child('mvhd')!;
  final total = durations.fold(0, (a, b) => a + b);
  final mediaScale = _u32(mdhd.data, _versionShift(mdhd.data, 12));
  final movieScale = _u32(mvhd.data, _versionShift(mvhd.data, 12));
  final movieDuration = total * movieScale ~/ mediaScale;
  _setDuration(mdhd.data, 16, total);
  _setDuration(mvhd.data, 16, movieDuration);
  _setDuration(tkhd, 20, movieDuration);

  final ftyp = _Tree('ftyp', ascii.encode('M4A \x00\x00\x00\x00M4A mp42isom'));
  final head = ftyp.length + moov.length;
  final audio = samples.takeBytes();
  // The one chunk starts right after the `mdat` header.
  ByteData.sublistView(stco.data)
    ..setUint32(4, 1)
    ..setUint32(8, head + 8);
  return (BytesBuilder(copy: false)
        ..add(ftyp.bytes())
        ..add(moov.bytes())
        ..add(_u32Bytes(audio.length + 8))
        ..add(ascii.encode('mdat'))
        ..add(audio))
      .takeBytes();
}

/// Writes the file at [from], flattened, to [to]; false (nothing
/// written) when it isn't a fragmented MP4. Reads the whole file: run it
/// in an isolate.
bool flattenMp4File(String from, String to) {
  final flat = flattenMp4(File(from).readAsBytesSync());
  if (flat == null) return false;
  File(to).writeAsBytesSync(flat, flush: true);
  return true;
}

/// Whether [bytes] (the start of a file will do, if it has the `moov`) is
/// a fragmented MP4.
bool isFragmentedMp4(Uint8List bytes) {
  final moov = _find(_children(bytes, 0, bytes.length), 'moov');
  return moov != null &&
      _children(bytes, moov.body, moov.end).any((b) => b.type == 'mvex');
}

class _Box {
  _Box(this.type, this.start, this.body, this.end);
  final String type;
  final int start, body, end;
}

/// The boxes in [from]..[to]; stops at one that doesn't fit.
List<_Box> _children(Uint8List b, int from, int to) {
  final boxes = <_Box>[];
  var at = from;
  while (at + 8 <= to) {
    var size = _u32(b, at);
    var body = at + 8;
    if (size == 1) {
      if (at + 16 > to) break;
      size = _u64(b, at + 8);
      body = at + 16;
    } else if (size == 0) {
      size = to - at;
    }
    if (size < 8 || at + size > to) break;
    boxes.add(
      _Box(
        ascii.decode(b.sublist(at + 4, at + 8), allowInvalid: true),
        at,
        body,
        at + size,
      ),
    );
    at += size;
  }
  return boxes;
}

_Box? _find(List<_Box> boxes, String type) {
  for (final box in boxes) {
    if (box.type == type) return box;
  }
  return null;
}

/// A box whose children can be changed: the containers on the way to the
/// sample tables; every other box is kept as bytes.
class _Tree {
  _Tree(this.type, this.data) : children = [];
  _Tree.container(this.type, this.children) : data = Uint8List(0);

  static const _containers = {'moov', 'trak', 'mdia', 'minf', 'stbl', 'mvex'};

  factory _Tree.parse(Uint8List b, _Box box) => _containers.contains(box.type)
      ? _Tree.container(box.type, [
          for (final child in _children(b, box.body, box.end))
            _Tree.parse(b, child),
        ])
      : _Tree(box.type, Uint8List.fromList(b.sublist(box.body, box.end)));

  final String type;
  final Uint8List data;
  final List<_Tree> children;

  bool get _isContainer => _containers.contains(type);

  _Tree? child(String type) {
    for (final c in children) {
      if (c.type == type) return c;
    }
    return null;
  }

  Iterable<_Tree> all(String type) => children.where((c) => c.type == type);

  int get length =>
      8 +
      (_isContainer ? children.fold(0, (a, c) => a + c.length) : data.length);

  Uint8List bytes() {
    final out = BytesBuilder(copy: false)
      ..add(_u32Bytes(length))
      ..add(ascii.encode(type));
    if (_isContainer) {
      for (final c in children) {
        out.add(c.bytes());
      }
    } else {
      out.add(data);
    }
    return out.takeBytes();
  }
}

/// Offset of a field in a full box's [body] that sits at [v0] in version
/// 0; version 1 widens the times before it to 64 bits.
int _versionShift(Uint8List body, int v0) => body[0] == 1 ? v0 + 8 : v0;

/// Writes a duration at [v0] (its place in version 0) of a full box.
void _setDuration(Uint8List body, int v0, int value) {
  final view = ByteData.sublistView(body);
  if (body[0] == 1) {
    view.setUint64(v0 + 8, value);
  } else {
    view.setUint32(v0, value.clamp(0, 0xffffffff));
  }
}

int _u32(Uint8List b, int at) => ByteData.sublistView(b).getUint32(at);
int _i32(Uint8List b, int at) => ByteData.sublistView(b).getInt32(at);
int _u64(Uint8List b, int at) => ByteData.sublistView(b).getUint64(at);
Uint8List _u32Bytes(int v) => Uint8List(4)..buffer.asByteData().setUint32(0, v);

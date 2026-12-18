part of '../tag_writer.dart';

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
      // A size past the end of the file is a broken file.
      if (size < 8 || size > length - at) break;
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
        final wide = type == 'co64';
        // No more entries than the box holds, whatever its count says.
        final count = min(
          data.getUint32(at + 12),
          (size - 16) ~/ (wide ? 8 : 4),
        );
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

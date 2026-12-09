import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/services/mp4_flatten.dart';

Uint8List box(String type, List<int> body) => Uint8List.fromList([
  ...u32(body.length + 8),
  ...ascii.encode(type),
  ...body,
]);

List<int> u32(int v) => [v >> 24 & 255, v >> 16 & 255, v >> 8 & 255, v & 255];

/// A full box's version and flags.
List<int> full(int flags) => u32(flags);

/// A fragmented file like YouTube's: one audio track, its samples in two
/// fragments, the first with sizes and durations per sample, the second
/// with the defaults from `trex`.
Uint8List fragmented() {
  final moov = box('moov', [
    ...box('mvhd', [
      ...full(0),
      ...u32(0),
      ...u32(0),
      ...u32(1000),
      ...u32(0),
      ...List.filled(80, 0),
    ]),
    ...box('trak', [
      ...box('tkhd', [
        ...full(3),
        ...u32(0),
        ...u32(0),
        ...u32(1),
        ...u32(0),
        ...u32(0),
        ...List.filled(60, 0),
      ]),
      ...box('edts', box('elst', [...full(0), ...u32(0)])),
      ...box('mdia', [
        ...box('mdhd', [
          ...full(0),
          ...u32(0),
          ...u32(0),
          ...u32(44100),
          ...u32(0),
          ...u32(0),
        ]),
        ...box(
          'minf',
          box('stbl', [
            ...box('stsd', [...full(0), ...u32(0)]),
            ...box('stts', [...full(0), ...u32(0)]),
            ...box('stsc', [...full(0), ...u32(0)]),
            ...box('stsz', [...full(0), ...u32(0), ...u32(0)]),
            ...box('stco', [...full(0), ...u32(0)]),
          ]),
        ),
      ]),
    ]),
    ...box(
      'mvex',
      box('trex', [
        ...full(0),
        ...u32(1),
        ...u32(1),
        ...u32(1024),
        ...u32(2),
        ...u32(0),
      ]),
    ),
    ...box('udta', ascii.encode('tags')),
  ]);
  // Fragment 1: two samples, sizes 3 and 1, durations 1024 and 512; the
  // data offset counts from the start of the moof.
  Uint8List moof1(int offset) => box('moof', [
    ...box('mfhd', [...full(0), ...u32(1)]),
    ...box('traf', [
      ...box('tfhd', [...full(0x20000), ...u32(1)]),
      ...box('trun', [
        ...full(0x301),
        ...u32(2),
        ...u32(offset),
        ...u32(1024),
        ...u32(3),
        ...u32(512),
        ...u32(1),
      ]),
    ]),
  ]);
  final m1 = moof1(0);
  final first = moof1(m1.length + 8);
  // Fragment 2: one sample with the defaults (size 2, duration 1024).
  Uint8List moof2(int offset) => box('moof', [
    ...box('mfhd', [...full(0), ...u32(2)]),
    ...box('traf', [
      ...box('tfhd', [...full(0x20000), ...u32(1)]),
      ...box('trun', [...full(0x1), ...u32(1), ...u32(offset)]),
    ]),
  ]);
  final second = moof2(moof2(0).length + 8);
  return Uint8List.fromList([
    ...box('ftyp', ascii.encode('dash\x00\x00\x00\x00iso6mp41')),
    ...moov,
    ...first,
    ...box('mdat', [1, 2, 3, 4]),
    ...second,
    ...box('mdat', [5, 6]),
  ]);
}

/// Boxes at the top of [b], by type, as (start of body, end).
Map<String, (int, int)> topBoxes(Uint8List b) {
  final view = ByteData.sublistView(b);
  final boxes = <String, (int, int)>{};
  for (var at = 0; at < b.length;) {
    final size = view.getUint32(at);
    boxes[ascii.decode(b.sublist(at + 4, at + 8))] = (at + 8, at + size);
    at += size;
  }
  return boxes;
}

/// The body of the first [type] box inside [b] (a plain search).
Uint8List inner(Uint8List b, String type) {
  final at = String.fromCharCodes(b).indexOf(type);
  final size = ByteData.sublistView(b).getUint32(at - 4);
  return b.sublist(at + 4, at - 4 + size);
}

void main() {
  test('puts the pieces together, samples as they are', () {
    final input = fragmented();
    expect(isFragmentedMp4(input), isTrue);
    final flat = flattenMp4(input)!;
    expect(isFragmentedMp4(flat), isFalse);

    final top = topBoxes(flat);
    expect(top.keys, ['ftyp', 'moov', 'mdat']);
    final (start, end) = top['mdat']!;
    expect(flat.sublist(start, end), [1, 2, 3, 4, 5, 6]);

    final view = ByteData.sublistView;
    final stsz = inner(flat, 'stsz');
    expect(view(stsz).getUint32(8), 3, reason: 'three samples');
    expect(
      [for (var i = 0; i < 3; i++) view(stsz).getUint32(12 + i * 4)],
      [3, 1, 2],
    );
    final stco = inner(flat, 'stco');
    expect(view(stco).getUint32(8), start, reason: 'the chunk is the mdat');
    final stts = inner(flat, 'stts');
    expect(view(stts).getUint32(4), 3, reason: 'runs: 1024, 512, 1024');

    // 2560 at 44.1 kHz; the movie counts in thousandths.
    expect(view(inner(flat, 'mdhd')).getUint32(16), 2560);
    expect(view(inner(flat, 'mvhd')).getUint32(16), 2560 * 1000 ~/ 44100);
    expect(String.fromCharCodes(flat).contains('mvex'), isFalse);
    expect(String.fromCharCodes(flat).contains('edts'), isFalse);
    expect(
      String.fromCharCodes(flat).contains('udta'),
      isTrue,
      reason: 'tags kept',
    );
  });

  test('leaves a plain file alone', () {
    final flat = flattenMp4(fragmented())!;
    expect(flattenMp4(flat), isNull);
    expect(
      flattenMp4(Uint8List.fromList(utf8.encode('ID3 not an mp4'))),
      isNull,
    );
  });
}

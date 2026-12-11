import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:offbeat/services/pasted_picture.dart';

/// A 2x2 32-bit bitmap the way browsers copy one: plain 40-byte header,
/// spare byte zero.
Uint8List dib32() {
  final b = ByteData(40 + 16);
  b
    ..setUint32(0, 40, Endian.little)
    ..setInt32(4, 2, Endian.little)
    ..setInt32(8, 2, Endian.little)
    ..setUint16(12, 1, Endian.little)
    ..setUint16(14, 32, Endian.little);
  for (var i = 0; i < 4; i++) {
    // Blue, green, red, spare.
    b
      ..setUint8(40 + i * 4, 10)
      ..setUint8(41 + i * 4, 20)
      ..setUint8(42 + i * 4, 200);
  }
  return b.buffer.asUint8List();
}

void main() {
  test('a copied bitmap becomes a solid PNG', () {
    final png = pngFromDib(dib32())!;
    final picture = img.decodePng(png)!;
    expect(picture.width, 2);
    expect(picture.height, 2);
    final pixel = picture.getPixel(0, 0);
    expect([pixel.r, pixel.g, pixel.b], [200, 20, 10]);
    expect(picture.numChannels, 3);
  });

  test('too little to be a bitmap', () {
    expect(pngFromDib(Uint8List(10)), isNull);
  });

  test('the address comes from the copied page snippet', () {
    expect(
      imageAddress(
        html:
            'Version:0.9\r\nStartHTML:1\r\n<html><body><!--StartFragment-->'
            '<img alt="x" src="https://example.com/a.jpg?w=1&amp;h=2">',
        text: 'something else',
      ),
      'https://example.com/a.jpg?w=1&h=2',
    );
  });

  test('a copied image address works, other text does not', () {
    expect(
      imageAddress(text: ' https://example.com/a.png '),
      'https://example.com/a.png',
    );
    expect(imageAddress(text: 'Sum 41 cover'), isNull);
    expect(imageAddress(text: 'https://a.com/x y'), isNull);
    expect(imageAddress(), isNull);
  });
}

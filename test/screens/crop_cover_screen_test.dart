import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:offbeat/screens/crop_cover_screen.dart';

void main() {
  test('saves the cropped square as a 1000×1000 JPEG', () async {
    // 400×400 red pixels, as the crop screen captures them.
    final rgba = Uint8List(400 * 400 * 4);
    for (var i = 0; i < rgba.length; i += 4) {
      rgba
        ..[i] = 255
        ..[i + 3] = 255;
    }

    final jpeg = await encodeCoverJpeg(rgba, 400, 400);

    expect(jpeg.sublist(0, 2), [0xFF, 0xD8]); // JPEG start marker
    final decoded = img.decodeJpg(jpeg)!;
    expect((decoded.width, decoded.height), (coverSize, coverSize));
    expect(decoded.getPixel(500, 500).r, greaterThan(240));
  });
}

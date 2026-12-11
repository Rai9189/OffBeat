import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;

import 'cover_search.dart';

const _channel = MethodChannel('offbeat/clipboard');

/// Nothing usable on the clipboard; [message] says what to do.
class PasteException implements Exception {
  const PasteException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// What a browser's "Copy image" (or "Copy image address") left on the
/// laptop's clipboard, as image bytes, for a cover.
Future<Uint8List> pastedPicture() async {
  final found =
      await _channel.invokeMapMethod<String, Object?>('read') ?? const {};
  final png = found['png'];
  if (png is Uint8List && png.isNotEmpty) return png;
  final dib = found['dib'];
  if (dib is Uint8List) {
    final picture = pngFromDib(dib);
    if (picture != null) return picture;
  }
  final address = imageAddress(
    html: found['html'] as String?,
    text: found['text'] as String?,
  );
  if (address == null) {
    throw const PasteException(
      'No picture to paste. In your browser, right-click a picture and '
      'choose Copy image.',
    );
  }
  return downloadBytes(address);
}

/// A copied bitmap (Windows' CF_DIB: a bitmap file without its first 14
/// bytes) as PNG; null if it can't be read.
Uint8List? pngFromDib(Uint8List dib) {
  if (dib.length < 40) return null;
  final header = ByteData.sublistView(dib);
  final size = header.getUint32(0, Endian.little);
  final bits = header.getUint16(14, Endian.little);
  final compression = header.getUint32(16, Endian.little);
  var colors = header.getUint32(32, Endian.little);
  if (colors == 0 && bits <= 8) colors = 1 << bits;
  // Plain 40-byte headers keep their three color masks after them.
  final masks = size == 40 && compression == 3 ? 12 : 0;
  final pixels = 14 + size + masks + colors * 4;

  final file = BytesBuilder()
    ..add([0x42, 0x4D]) // "BM"
    ..add(_u32(14 + dib.length))
    ..add(_u32(0))
    ..add(_u32(pixels))
    ..add(dib);
  final picture = img.decodeBmp(file.toBytes());
  if (picture == null) return null;
  // Browsers leave the spare byte of 32-bit bitmaps at zero, which would
  // read as fully see-through; a cover is never meant to be.
  final solid = picture.convert(numChannels: 3);
  return img.encodePng(solid);
}

List<int> _u32(int value) =>
    (ByteData(4)..setUint32(0, value, Endian.little)).buffer.asUint8List();

/// The picture's address: from the page snippet a browser copies along with
/// an image, else a copied link that looks like one.
String? imageAddress({String? html, String? text}) {
  if (html != null) {
    final src = RegExp(
      r'''<img[^>]*?\ssrc\s*=\s*["']([^"']+)["']''',
      caseSensitive: false,
    ).firstMatch(html)?.group(1);
    if (src != null &&
        (src.startsWith('http') || src.startsWith('data:image'))) {
      return src.replaceAll('&amp;', '&');
    }
  }
  final link = text?.trim();
  if (link != null &&
      (link.startsWith('http://') ||
          link.startsWith('https://') ||
          link.startsWith('data:image')) &&
      !link.contains(RegExp(r'\s'))) {
    return link;
  }
  return null;
}

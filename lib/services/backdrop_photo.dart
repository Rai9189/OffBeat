import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// A photo chosen as the background, kept in the app's folder: a sharp
/// copy at screen size, and the blurred copy that is shown.
///
/// The blur is done once, here, and saved: blurring live behind scrolling
/// lists would make slower phones stutter.
Future<Directory> _folder() async {
  final dir = Directory(
    p.join((await getApplicationSupportDirectory()).path, 'backdrop'),
  );
  await dir.create(recursive: true);
  return dir;
}

/// Saves [bytes] (any image) as the sharp copy, then returns the path of
/// the shown copy, blurred by [blur].
Future<String> setBackdropPhoto(Uint8List bytes, double blur) async {
  final dir = await _folder();
  final source = p.join(dir.path, 'source.jpg');
  await Isolate.run(() => _saveSource(bytes, source));
  return blurBackdropPhoto(blur);
}

/// Makes a new shown copy from the sharp one, blurred by [blur] (0-16).
/// Each gets its own file name, so the screen picks up the change.
Future<String> blurBackdropPhoto(double blur) async {
  final dir = await _folder();
  final source = p.join(dir.path, 'source.jpg');
  final out = p.join(
    dir.path,
    'backdrop-${DateTime.now().millisecondsSinceEpoch}.jpg',
  );
  await Isolate.run(() => _blur(source, out, blur.round()));
  return out;
}

/// Longest side of the sharp copy: enough for a phone screen.
const _screenSize = 1600;

void _saveSource(Uint8List bytes, String to) {
  final decoded = img.decodeImage(bytes);
  if (decoded == null) throw const FormatException("Can't read this image");
  final upright = img.bakeOrientation(decoded);
  final scaled = upright.width >= upright.height
      ? img.copyResize(upright, width: _screenSize)
      : img.copyResize(upright, height: _screenSize);
  File(to).writeAsBytesSync(img.encodeJpg(scaled, quality: 88));
}

void _blur(String from, String to, int blur) {
  final source = img.decodeJpg(File(from).readAsBytesSync())!;
  // Blurring a small copy is fast and, once stretched over the screen,
  // looks the same as blurring the big one.
  final small = blur == 0
      ? source
      : img.gaussianBlur(img.copyResize(source, width: 360), radius: blur);
  File(to).writeAsBytesSync(img.encodeJpg(small, quality: 90));
}

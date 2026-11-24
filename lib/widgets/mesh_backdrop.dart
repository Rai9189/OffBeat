import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme.dart';
import '../providers/theme_provider.dart';

/// The cover's colors, one per corner (top left, top right, bottom left,
/// bottom right): the cover shrunk to 2×2 pixels.
final coverCornersProvider = FutureProvider.family<List<Color>?, String>((
  ref,
  coverPath,
) async {
  try {
    final bytes = coverPath.startsWith('http')
        ? await _download(Uri.parse(coverPath))
        : await File(coverPath).readAsBytes();
    final codec = await ui.instantiateImageCodec(
      bytes,
      targetWidth: 2,
      targetHeight: 2,
    );
    final image = (await codec.getNextFrame()).image;
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    image.dispose();
    if (data == null) return null;
    return [
      for (var i = 0; i < 4; i++)
        Color.fromARGB(
          255,
          data.getUint8(i * 4),
          data.getUint8(i * 4 + 1),
          data.getUint8(i * 4 + 2),
        ),
    ];
  } catch (_) {
    return null;
  }
});

Future<Uint8List> _download(Uri url) async {
  final client = HttpClient();
  try {
    final response = await (await client.getUrl(url)).close();
    final builder = BytesBuilder(copy: false);
    await response.forEach(builder.add);
    return builder.takeBytes();
  } finally {
    client.close();
  }
}

/// The cover's colors as soft blobs drifting slowly behind Now Playing, like
/// a lava lamp. Still when the phone asks for less motion or "Reduce blur"
/// is on, so it costs nothing then.
class MeshBackdrop extends ConsumerStatefulWidget {
  const MeshBackdrop({super.key, required this.coverPath, this.moving = true});

  final String? coverPath;

  /// False for small cards that sit on a page: they stay still.
  final bool moving;

  @override
  ConsumerState<MeshBackdrop> createState() => _MeshBackdropState();
}

class _MeshBackdropState extends ConsumerState<MeshBackdrop>
    with SingleTickerProviderStateMixin {
  // One slow lap; the blobs' paths repeat after it.
  late final _clock = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 30),
  );

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final path = widget.coverPath;
    final corners = path == null
        ? null
        : ref.watch(coverCornersProvider(path)).value;
    final still =
        !widget.moving ||
        MediaQuery.disableAnimationsOf(context) ||
        ref.watch(reduceBlurProvider);
    if (still || corners == null) {
      _clock.stop();
    } else if (!_clock.isAnimating) {
      _clock.repeat();
    }

    final surface = context.colors.surface;
    return RepaintBoundary(
      child: AnimatedSwitcher(
        duration: context.motion(const Duration(milliseconds: 800)),
        child: corners == null
            ? const SizedBox.expand()
            : CustomPaint(
                key: ValueKey(path),
                size: Size.infinite,
                painter: _MeshPainter(
                  corners: corners,
                  clock: _clock,
                  // Keeps the text readable over bright covers.
                  veil: surface.withValues(alpha: 0.5),
                ),
              ),
      ),
    );
  }
}

class _MeshPainter extends CustomPainter {
  _MeshPainter({required this.corners, required this.clock, required this.veil})
    : super(repaint: clock);

  final List<Color> corners;
  final Animation<double> clock;
  final Color veil;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    // The average color first, so no gaps show between the blobs.
    canvas.drawRect(
      rect,
      Paint()
        ..color = Color.lerp(
          Color.lerp(corners[0], corners[3], 0.5),
          Color.lerp(corners[1], corners[2], 0.5),
          0.5,
        )!,
    );
    final t = clock.value * 2 * math.pi;
    final radius = size.longestSide * 0.75;
    for (var i = 0; i < 4; i++) {
      // Each blob circles its own corner, at its own pace.
      final home = Offset(i.isEven ? 0.2 : 0.8, i < 2 ? 0.2 : 0.8);
      final center = Offset(
        (home.dx + 0.15 * math.sin(t * (i + 1) + i)) * size.width,
        (home.dy + 0.15 * math.cos(t * (4 - i) + i * 2)) * size.height,
      );
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..shader = ui.Gradient.radial(center, radius, [
            corners[i],
            corners[i].withValues(alpha: 0),
          ]),
      );
    }
    canvas.drawRect(rect, Paint()..color = veil);
  }

  @override
  bool shouldRepaint(_MeshPainter old) =>
      old.corners != corners || old.veil != veil;
}

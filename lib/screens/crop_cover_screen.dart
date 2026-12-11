import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:image/image.dart' as img;

import '../core/theme.dart';
import '../core/utils/friendly_error.dart';
import '../widgets/empty_state.dart';
import '../widgets/loading.dart';
import '../widgets/toast.dart';

/// Size of the saved cover, in pixels.
const coverSize = 1000;

/// Lets the user choose the square part of [image] to use as the cover:
/// drag to move, pinch to zoom. Returns a [coverSize] JPEG, or null.
class CropCoverScreen extends StatefulWidget {
  const CropCoverScreen({super.key, required this.image});

  final Uint8List image;

  static Route<Uint8List> route(Uint8List image) =>
      MaterialPageRoute(builder: (_) => CropCoverScreen(image: image));

  @override
  State<CropCoverScreen> createState() => _CropCoverScreenState();
}

class _CropCoverScreenState extends State<CropCoverScreen> {
  final _boundary = GlobalKey();
  final _transform = TransformationController();
  late final Future<ui.Image> _decoded = decodeImageFromList(widget.image);
  bool _saving = false;

  /// Square side the transform was centered for.
  double? _centeredFor;

  @override
  void dispose() {
    _transform.dispose();
    super.dispose();
  }

  Future<void> _done() async {
    setState(() => _saving = true);
    try {
      final boundary =
          _boundary.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
      final shot = await boundary.toImage(
        pixelRatio: coverSize / boundary.size.width,
      );
      final rgba = await shot.toByteData();
      final width = shot.width;
      final height = shot.height;
      shot.dispose();
      final jpeg = await encodeCoverJpeg(
        rgba!.buffer.asUint8List(),
        width,
        height,
      );
      if (mounted) Navigator.of(context).pop(jpeg);
    } catch (error) {
      // Without this the button stayed off and the screen was stuck.
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(toast(failureMessage("Couldn't save the cover.", error)));
    }
  }

  /// Back to the picture centered, unzoomed.
  void _reset() => setState(() => _centeredFor = null);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Crop cover')),
      body: FutureBuilder(
        future: _decoded,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return EmptyState(
              icon: Icons.broken_image_outlined,
              title: "Couldn't open this picture",
              hint: "It may be damaged or in a format we can't read.",
              action: FilledButton.tonal(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Go back'),
              ),
            );
          }
          final picture = snapshot.data;
          if (picture == null) {
            return const DelayedSpinner();
          }
          return LayoutBuilder(
            builder: (context, constraints) {
              // Leaves room under the square for the hint and the buttons.
              final side =
                  (constraints.maxWidth - 32 < constraints.maxHeight - 160
                          ? constraints.maxWidth - 32
                          : constraints.maxHeight - 160)
                      .clamp(100.0, 600.0);
              // The picture's shorter side fills the square, so it can be
              // moved along the longer one.
              final aspect = picture.width / picture.height;
              final width = aspect >= 1 ? side * aspect : side;
              final height = aspect >= 1 ? side : side / aspect;
              if (_centeredFor != side) {
                _centeredFor = side;
                _transform.value = Matrix4.translationValues(
                  -(width - side) / 2,
                  -(height - side) / 2,
                  0,
                );
              }

              return Column(
                children: [
                  const SizedBox(height: 16),
                  Center(
                    child: SizedBox.square(
                      dimension: side,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          RepaintBoundary(
                            key: _boundary,
                            child: ClipRect(
                              child: InteractiveViewer(
                                transformationController: _transform,
                                constrained: false,
                                minScale: 1,
                                maxScale: 6,
                                child: SizedBox(
                                  width: width,
                                  height: height,
                                  child: Image.memory(
                                    widget.image,
                                    fit: BoxFit.fill,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          // Outside the boundary, so the grid isn't saved;
                          // IgnorePointer lets drags reach the picture.
                          const IgnorePointer(
                            child: CustomPaint(painter: _GridPainter()),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      'Drag to move, pinch to zoom.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: context.colors.onSurfaceVariant),
                    ),
                  ),
                  const Spacer(),
                  SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                      child: Row(
                        children: [
                          TextButton.icon(
                            onPressed: _saving ? null : _reset,
                            icon: const Icon(Icons.restart_alt_rounded),
                            label: const Text('Reset'),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: FilledButton(
                              onPressed: _saving ? null : _done,
                              style: FilledButton.styleFrom(
                                minimumSize: const Size.fromHeight(48),
                              ),
                              child: _saving
                                  ? const SizedBox.square(
                                      dimension: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Text('Use cover'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }
}

/// Rule-of-thirds lines and a frame over the crop square.
class _GridPainter extends CustomPainter {
  const _GridPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = Colors.white.withValues(alpha: 0.6)
      ..strokeWidth = 1;
    for (var i = 1; i < 3; i++) {
      final x = size.width * i / 3;
      final y = size.height * i / 3;
      canvas
        ..drawLine(Offset(x, 0), Offset(x, size.height), line)
        ..drawLine(Offset(0, y), Offset(size.width, y), line);
    }
    canvas.drawRect(
      Offset.zero & size,
      line
        ..strokeWidth = 2
        ..style = PaintingStyle.stroke,
    );
  }

  @override
  bool shouldRepaint(_GridPainter oldDelegate) => false;
}

/// Encodes raw RGBA pixels as a JPEG in a background isolate. JPEG keeps
/// the cover small inside the MP3 (PNG would be several times bigger).
Future<Uint8List> encodeCoverJpeg(Uint8List rgba, int width, int height) =>
    Isolate.run(() {
      final image = img.Image.fromBytes(
        width: width,
        height: height,
        bytes: rgba.buffer,
        numChannels: 4,
      );
      final square = width == coverSize && height == coverSize
          ? image
          : img.copyResize(image, width: coverSize, height: coverSize);
      return img.encodeJpg(square, quality: 90);
    });

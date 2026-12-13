import 'package:flutter/material.dart';

import '../core/theme.dart';

/// Shorter than this, a cover looks blurry on the big Now Playing cover.
const smallPictureSide = 500;

/// Whether a [width] x [height] picture is too small for a sharp cover.
bool isSmallPicture(int width, int height) =>
    (width < height ? width : height) < smallPictureSide;

/// The size of the picture in [image] ("1200 × 1200"), and a warning with
/// [hint] when it is small, so a blurry preview isn't saved as the cover
/// by mistake.
class PictureSizeNote extends StatefulWidget {
  const PictureSizeNote({super.key, required this.image, required this.hint});

  final ImageProvider image;

  /// How to get a bigger picture, shown when this one is small.
  final String hint;

  @override
  State<PictureSizeNote> createState() => _PictureSizeNoteState();
}

class _PictureSizeNoteState extends State<PictureSizeNote> {
  ImageStream? _stream;
  late final _listener = ImageStreamListener((info, _) {
    if (mounted) {
      setState(() => _size = (info.image.width, info.image.height));
    }
  });
  (int, int)? _size;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _stream?.removeListener(_listener);
    _stream = widget.image.resolve(createLocalImageConfiguration(context))
      ..addListener(_listener);
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = _size;
    if (size == null) return const SizedBox.shrink();
    final (width, height) = size;
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final small = isSmallPicture(width, height);
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            small ? '$width × $height · Small' : '$width × $height',
            style: textTheme.labelLarge?.copyWith(
              color: small ? colors.error : colors.onSurfaceVariant,
              fontWeight: small ? FontWeight.w700 : null,
            ),
          ),
          if (small)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                widget.hint,
                textAlign: TextAlign.center,
                style: textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

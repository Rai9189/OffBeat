import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme.dart';
import '../providers/theme_provider.dart';

/// Frosted glass: whatever scrolls behind shows through, blurred and
/// tinted. Used for the top bars, the mini player and the tab bar.
class Glass extends ConsumerWidget {
  const Glass({
    super.key,
    this.child = const SizedBox.expand(),
    this.color,
    this.borderRadius = BorderRadius.zero,
    this.outlined = false,
  });

  final Widget child;

  /// Tint over the blur. Defaults to the page background, a bit see-through.
  final Color? color;
  final BorderRadius borderRadius;

  /// A hairline edge, so a floating piece stands apart from what's behind.
  final bool outlined;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final tint = color ?? colors.surface.withValues(alpha: 0.72);
    final solid = ref.watch(reduceBlurProvider);
    final box = DecoratedBox(
      decoration: BoxDecoration(
        // Without the blur, see-through would just look muddled: the tint
        // is laid on the page color instead. (Making the tint itself opaque
        // turned a faint white wash into solid white.)
        color: solid ? Color.alphaBlend(tint, colors.surface) : tint,
        borderRadius: borderRadius,
        border: outlined
            ? Border.all(color: colors.onSurface.withValues(alpha: 0.08))
            : null,
      ),
      child: child,
    );
    return ClipRRect(
      borderRadius: borderRadius,
      child: solid
          ? box
          : BackdropFilter(
              // 12, not 24: about half the work per frame, and under a
              // 72% tint the difference barely shows.
              filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
              child: box,
            ),
    );
  }
}

/// Tint for floating glass pieces: a step above the page, so they read as
/// cards even over an empty background.
extension GlassColors on ColorScheme {
  Color get glassRaised => surfaceContainerHigh.withValues(alpha: 0.78);
}

/// A sheet from the bottom in raised glass with a handle on top, so every
/// sheet in the app looks and closes the same way.
Future<T?> showGlassSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) => showModalBottomSheet<T>(
  context: context,
  isScrollControlled: true,
  backgroundColor: Colors.transparent,
  builder: (sheetContext) => GlassSheet(child: Builder(builder: builder)),
);

/// The look of [showGlassSheet]: glass, rounded top, a handle that shows
/// the sheet can be pulled down, and room for the system bar below.
class GlassSheet extends StatelessWidget {
  const GlassSheet({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Glass(
      color: colors.glassRaised,
      borderRadius: const BorderRadius.vertical(
        top: Radius.circular(Radii.large),
      ),
      child: SafeArea(
        top: false,
        child: Material(
          type: MaterialType.transparency,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(top: 10, bottom: 12),
                decoration: BoxDecoration(
                  color: colors.onSurface.withValues(alpha: 0.3),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Flexible(child: child),
            ],
          ),
        ),
      ),
    );
  }
}

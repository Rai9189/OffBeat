import 'dart:io';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/layout.dart';
import '../core/theme.dart';
import '../providers/theme_provider.dart';
import 'app_backdrop.dart';

/// Frosted glass: whatever scrolls behind shows through, blurred and
/// tinted. Used for the top bars, the mini player and the tab bar.
class Glass extends ConsumerWidget {
  const Glass({
    super.key,
    this.child = const SizedBox.expand(),
    this.color,
    this.borderRadius = BorderRadius.zero,
    this.outlined = false,
    this.outlineAlpha = 0.08,
  });

  final Widget child;

  /// Tint over the blur. Defaults to the page background, a bit see-through.
  final Color? color;
  final BorderRadius borderRadius;

  /// A hairline edge, so a floating piece stands apart from what's behind.
  final bool outlined;

  /// How strong the [outlined] edge is.
  final double outlineAlpha;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final tint = color ?? colors.surface.withValues(alpha: 0.72);
    final solid = ref.watch(reduceBlurProvider);
    // A top bar over a picture background, with Less blur on: a solid bar
    // cut a band out of the picture. It shows its own piece of the same
    // picture instead, so the page runs on under it.
    if (solid &&
        color == null &&
        borderRadius == BorderRadius.zero &&
        ref.watch(appearanceProvider.select((a) => a.backdrop.isPicture))) {
      return ClipRRect(
        borderRadius: borderRadius,
        child: Stack(
          fit: StackFit.passthrough,
          children: [
            Positioned.fill(
              child: IgnorePointer(
                child: _ScreenAligned(
                  screen: MediaQuery.sizeOf(context),
                  child: const AppBackdrop(),
                ),
              ),
            ),
            child,
          ],
        ),
      );
    }
    final box = DecoratedBox(
      decoration: BoxDecoration(
        // Without the blur, see-through would just look muddled: the tint
        // is laid on the page color instead. (Making the tint itself opaque
        // turned a faint white wash into solid white.)
        color: solid ? Color.alphaBlend(tint, colors.surface) : tint,
        borderRadius: borderRadius,
        border: outlined
            ? Border.all(
                color: colors.onSurface.withValues(alpha: outlineAlpha),
              )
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

/// Lays [child] out at the size of the [screen] and paints the part of it
/// under this box, as if the box were a window onto it.
class _ScreenAligned extends SingleChildRenderObjectWidget {
  const _ScreenAligned({required this.screen, required super.child});

  final Size screen;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderScreenAligned(screen);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderScreenAligned renderObject,
  ) => renderObject.screen = screen;
}

class _RenderScreenAligned extends RenderProxyBox {
  _RenderScreenAligned(this._screen);

  Size _screen;
  set screen(Size value) {
    if (value == _screen) return;
    _screen = value;
    markNeedsLayout();
  }

  @override
  void performLayout() {
    child?.layout(BoxConstraints.tight(_screen));
    size = constraints.biggest;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    if (child == null) return;
    final onScreen = localToGlobal(Offset.zero);
    context.pushClipRect(
      needsCompositing,
      offset,
      Offset.zero & size,
      (context, offset) => context.paintChild(child, offset - onScreen),
    );
  }
}

/// Tint for floating glass pieces: a step above the page, so they read as
/// cards even over an empty background. Light mode is nearly solid: the
/// page dimmed behind a sheet showed through and made it a muddy grey.
extension GlassColors on ColorScheme {
  Color get glassRaised => surfaceContainerHigh.withValues(
    alpha: brightness == Brightness.light ? 0.94 : 0.78,
  );
}

/// A sheet from the bottom in raised glass with a handle on top, so every
/// sheet in the app looks and closes the same way. On the laptop it is a
/// dialog in the middle of the window instead, as desktop apps do. On a
/// phone turned sideways (wide but short) it is a panel along the right
/// edge: a dialog filled the whole screen, and this way the page stays in
/// view.
///
/// [maxWidth] is the dialog's, for content laid out in columns there.
Future<T?> showGlassSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  double maxWidth = 520,
}) {
  if (context.isWideLayout) {
    final themes = InheritedTheme.capture(
      from: context,
      to: Navigator.of(context, rootNavigator: true).context,
    );
    final size = MediaQuery.sizeOf(context);
    if (size.height < sidePanelHeight) {
      return showGeneralDialog<T>(
        context: context,
        barrierDismissible: true,
        barrierLabel: 'Close',
        barrierColor: Colors.black.withValues(alpha: 0.4),
        transitionDuration: context.motion(const Duration(milliseconds: 220)),
        transitionBuilder: (context, animation, _, child) => SlideTransition(
          position: Tween(begin: const Offset(1, 0), end: Offset.zero).animate(
            CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutCubic,
              reverseCurve: Curves.easeInCubic,
            ),
          ),
          child: child,
        ),
        pageBuilder: (dialogContext, _, _) => themes.wrap(
          GlassSidePanel(
            width: (size.width / 2).clamp(360.0, 460.0),
            child: Builder(builder: builder),
          ),
        ),
      );
    }
    return showGeneralDialog<T>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Close',
      barrierColor: Colors.black.withValues(alpha: 0.4),
      transitionDuration: context.motion(const Duration(milliseconds: 180)),
      transitionBuilder: (context, animation, _, child) {
        final eased = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        return FadeTransition(
          opacity: eased,
          child: ScaleTransition(
            scale: Tween(begin: 0.96, end: 1.0).animate(eased),
            child: child,
          ),
        );
      },
      // Keeps the theme of the page it opened from: Now Playing is always
      // dark, also in light mode.
      pageBuilder: (dialogContext, _, _) => themes.wrap(
        GlassDialogBox(
          maxWidth: maxWidth,
          child: Builder(builder: builder),
        ),
      ),
    );
  }
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) => GlassSheet(child: Builder(builder: builder)),
  );
}

/// Wide windows shorter than this show sheets as a side panel: a phone
/// turned sideways.
const sidePanelHeight = 500.0;

/// A sheet's content as a panel along the right edge of a short, wide
/// screen: full height, scrolling, the page still showing on the left.
class GlassSidePanel extends StatelessWidget {
  const GlassSidePanel({super.key, required this.child, required this.width});

  final Widget child;
  final double width;

  @override
  Widget build(BuildContext context) {
    const radius = BorderRadius.horizontal(left: Radius.circular(Radii.large));
    return Align(
      alignment: Alignment.centerRight,
      child: SizedBox(
        width: width,
        height: double.infinity,
        child: Glass(
          color: context.colors.glassRaised,
          borderRadius: radius,
          outlined: true,
          child: SafeArea(
            left: false,
            child: Material(
              type: MaterialType.transparency,
              child: Padding(
                padding: const EdgeInsets.only(top: 12),
                // Sheets size to their content; here they get the height and
                // scroll inside it.
                child: Align(alignment: Alignment.topCenter, child: child),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A sheet's content as a dialog in the middle of a wide window: raised
/// glass, rounded all round, never taller than most of the window.
class GlassDialogBox extends StatelessWidget {
  const GlassDialogBox({super.key, required this.child, this.maxWidth = 520});

  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height;
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: maxWidth,
          maxHeight: height * 0.85,
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(Radii.large),
            boxShadow: const [
              BoxShadow(color: Color(0x40000000), blurRadius: 32),
            ],
          ),
          child: Glass(
            color: context.colors.glassRaised,
            borderRadius: BorderRadius.circular(Radii.large),
            outlined: true,
            child: Material(
              type: MaterialType.transparency,
              child: Padding(
                padding: const EdgeInsets.only(top: 16, bottom: 12),
                child: child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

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

/// A soft edge under a solid top bar (Less blur, plain background), so
/// what scrolls under it fades out instead of being cut off by a straight
/// line. Nothing otherwise: there the bar's blur or picture blends already.
/// Put it over the page, at the bar's bottom edge.
class GlassBarFade extends ConsumerWidget {
  const GlassBarFade({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final solid =
        ref.watch(reduceBlurProvider) &&
        !ref.watch(appearanceProvider.select((a) => a.backdrop.isPicture));
    if (!solid) return const SizedBox.shrink();
    final surface = context.colors.surface;
    return IgnorePointer(
      child: Container(
        // Longer on a phone: 24 was over before the eye caught it there.
        height: Platform.isAndroid ? 48 : 24,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [surface, surface.withValues(alpha: 0)],
          ),
        ),
      ),
    );
  }
}

/// A glass top bar that stays, with [search] under its title: the search
/// scrolls away with the list and slides back in as soon as the list is
/// scrolled back a little, so it is in reach from anywhere in a long list.
class SearchSliverAppBar extends StatelessWidget {
  const SearchSliverAppBar({
    super.key,
    required this.title,
    required this.search,
    this.actions,
  });

  final Widget title;
  final Widget search;
  final List<Widget>? actions;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    // The field and the room around it, growing with the text size.
    final height = 18 + MediaQuery.textScalerOf(context).scale(48);
    return SliverAppBar(
      pinned: true,
      floating: true,
      snap: true,
      title: title,
      actions: actions,
      backgroundColor: Colors.transparent,
      expandedHeight: kToolbarHeight + height,
      flexibleSpace: LayoutBuilder(
        builder: (context, box) {
          // What is left under the title row as the bar folds away.
          final below = (box.maxHeight - top - kToolbarHeight).clamp(
            0.0,
            height,
          );
          return Stack(
            fit: StackFit.expand,
            children: [
              const Glass(),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: below,
                child: ClipRect(
                  child: OverflowBox(
                    alignment: Alignment.bottomCenter,
                    minHeight: height,
                    maxHeight: height,
                    child: search,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

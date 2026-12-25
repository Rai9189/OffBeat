import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/layout.dart';
import '../core/theme.dart';
import '../providers/player_provider.dart';
import '../providers/power_provider.dart';
import '../providers/theme_provider.dart';
import '../widgets/cover_backdrop.dart';
import '../widgets/now_playing_view.dart';
import '../widgets/song_actions.dart';

/// Full-screen player, opened from the mini player. It slides up from the
/// bottom and goes back down the same way: with the ⌄ button, Back, or by
/// dragging it down.
class NowPlayingScreen extends StatefulWidget {
  const NowPlayingScreen({super.key, this.pull});

  /// Set when a finger is pulling the screen up from the mini player: it
  /// starts below the screen and follows the finger instead of sliding in.
  final NowPlayingPull? pull;

  /// [wide] is the laptop: no drag to close there, so the screen just
  /// fades and grows a touch into place, and the page below stops being
  /// drawn (a full-screen slide over a live page stuttered on a laptop).
  /// The name its route carries, so a shortcut can tell it is on top.
  static const routeName = 'now-playing';

  static Route<void> route({NowPlayingPull? pull, bool wide = false}) {
    if (wide) {
      return PageRouteBuilder<void>(
        settings: const RouteSettings(name: routeName),
        transitionDuration: const Duration(milliseconds: 260),
        reverseTransitionDuration: const Duration(milliseconds: 200),
        pageBuilder: (_, _, _) => const NowPlayingScreen(),
        transitionsBuilder: (context, animation, _, child) {
          final eased = CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
            reverseCurve: Curves.easeInCubic,
          );
          return FadeTransition(
            opacity: eased,
            child: ScaleTransition(
              scale: Tween(begin: 0.97, end: 1.0).animate(eased),
              child: child,
            ),
          );
        },
      );
    }
    return PageRouteBuilder<void>(
      settings: const RouteSettings(name: routeName),
      // The screen below shows while Now Playing is dragged down.
      opaque: false,
      transitionDuration: pull == null
          ? const Duration(milliseconds: 350)
          : Duration.zero,
      reverseTransitionDuration: const Duration(milliseconds: 300),
      pageBuilder: (_, _, _) => NowPlayingScreen(pull: pull),
      transitionsBuilder: (context, animation, _, child) {
        if (MediaQuery.disableAnimationsOf(context)) {
          return FadeTransition(opacity: animation, child: child);
        }
        return SlideTransition(
          position: Tween(begin: const Offset(0, 1), end: Offset.zero).animate(
            CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutCubic,
              reverseCurve: Curves.easeInCubic,
            ),
          ),
          child: child,
        );
      },
    );
  }

  @override
  State<NowPlayingScreen> createState() => _NowPlayingScreenState();
}

class _NowPlayingScreenState extends State<NowPlayingScreen>
    with SingleTickerProviderStateMixin {
  /// How far the screen is dragged down, in pixels.
  late final _drag = AnimationController.unbounded(vsync: this);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final pull = widget.pull;
    if (pull != null && !pull._attached) {
      // Starts just below the screen, under the finger.
      _drag.value = MediaQuery.sizeOf(context).height;
      pull._attach(
        onUpdate: (dy) => _onDragUpdate(
          DragUpdateDetails(globalPosition: Offset.zero, delta: Offset(0, dy)),
        ),
        onEnd: _settle,
      );
    }
  }

  @override
  void dispose() {
    _drag.dispose();
    super.dispose();
  }

  void _onDragUpdate(DragUpdateDetails details) {
    // Follows the finger 1:1; it can't go above its resting place.
    _drag.value = (_drag.value + details.delta.dy).clamp(0, double.infinity);
  }

  void _onDragEnd(DragEndDetails details) =>
      _settle(details.velocity.pixelsPerSecond.dy);

  void _settle(double velocity) {
    final height = MediaQuery.sizeOf(context).height;
    // A flick decides by its direction; a slow drag by how far it went.
    final close =
        velocity > 700 || (velocity > -300 && _drag.value > height * 0.25);
    if (close) {
      // The slide-down transition continues from where the finger left it.
      Navigator.of(context).pop();
    } else {
      // Springs back with the finger's speed, without overshooting.
      _drag.animateWith(
        SpringSimulation(
          SpringDescription.withDampingRatio(mass: 1, stiffness: 440),
          _drag.value,
          0,
          velocity,
        ),
      );
    }
  }

  // Watched, not only listened to: the laptop's screen stays on.
  @override
  Widget build(BuildContext context) =>
      KeepScreenOn(child: _AlwaysDark(child: _page(context)));

  Widget _page(BuildContext context) {
    return GestureDetector(
      onVerticalDragUpdate: _onDragUpdate,
      onVerticalDragEnd: _onDragEnd,
      child: AnimatedBuilder(
        animation: _drag,
        builder: (context, child) =>
            Transform.translate(offset: Offset(0, _drag.value), child: child),
        child: Scaffold(
          extendBodyBehindAppBar: true,
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            leading: IconButton(
              tooltip: 'Close',
              icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 32),
              onPressed: () => Navigator.of(context).pop(),
            ),
            title: const _PlayingFrom(),
            centerTitle: true,
            actions: const [NowPlayingActions()],
          ),
          body: const _RightClickMenu(
            child: Stack(
              children: [
                Positioned.fill(child: _CoverBackdrop()),
                SafeArea(child: NowPlayingView()),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Now Playing is dark in light mode too: a light veil over the blurred
/// cover washed its colors out to near white, and a dark cover under dark
/// text couldn't be read. Sheets opened from here stay dark with it.
class _AlwaysDark extends ConsumerWidget {
  const _AlwaysDark({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (Theme.of(context).brightness == Brightness.dark) return child;
    final look = ref.watch(appearanceProvider);
    final accent = ref.watch(coverAccentProvider).value ?? look.accent;
    return Theme(
      data: AppTheme.build(
        skin: look.skin,
        brightness: Brightness.dark,
        accent: accent,
      ),
      child: child,
    );
  }
}

/// A right click anywhere on the page opens the song's menu at the pointer,
/// the same menu as ⋮ in the corner, as songs in the lists do. Laptop only.
class _RightClickMenu extends ConsumerWidget {
  const _RightClickMenu({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      // Else screen readers find a second, nameless button here.
      excludeFromSemantics: true,
      onSecondaryTapUp: (details) {
        final song = ref.read(currentSongProvider).value;
        if (song == null || !context.isWideLayout) return;
        showSongActions(context, ref, song, at: details.globalPosition);
      },
      child: child,
    );
  }
}

/// "PLAYING FROM / Road trip" above the cover, when known.
class _PlayingFrom extends ConsumerWidget {
  const _PlayingFrom();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final from = ref.watch(playingFromProvider);
    if (from == null || from.isEmpty) return const SizedBox.shrink();
    final textTheme = Theme.of(context).textTheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'PLAYING FROM',
          style: textTheme.labelSmall?.copyWith(
            color: context.colors.onSurfaceVariant,
            letterSpacing: 1.2,
          ),
        ),
        Text(
          from,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: textTheme.titleSmall,
        ),
      ],
    );
  }
}

/// The playing song's cover, blurred behind the whole screen, so the page
/// takes on the album's look. Laid on the page color: with a picture behind
/// the app the page itself is see-through, and a song without a cover then
/// showed the screen below through Now Playing.
class _CoverBackdrop extends ConsumerWidget {
  const _CoverBackdrop();

  @override
  Widget build(BuildContext context, WidgetRef ref) => ColoredBox(
    color: context.colors.surface,
    child: CoverBackdrop(
      coverPath: ref.watch(currentSongProvider).value?.coverPath,
      fullScreen: true,
    ),
  );
}

/// A pull on the mini player, handed to the Now Playing screen it opens.
/// Moves made before the screen is built are kept and passed on.
class NowPlayingPull {
  double _pending = 0;
  double? _endVelocity;
  bool _attached = false;
  void Function(double dy)? _onUpdate;
  void Function(double velocity)? _onEnd;

  /// The finger moved by [dy] pixels (negative is up).
  void update(double dy) {
    final onUpdate = _onUpdate;
    onUpdate == null ? _pending += dy : onUpdate(dy);
  }

  /// The finger let go, moving at [velocity] pixels per second.
  void end(double velocity) {
    final onEnd = _onEnd;
    onEnd == null ? _endVelocity = velocity : onEnd(velocity);
  }

  void _attach({
    required void Function(double dy) onUpdate,
    required void Function(double velocity) onEnd,
  }) {
    _attached = true;
    _onUpdate = onUpdate;
    _onEnd = onEnd;
    if (_pending != 0) onUpdate(_pending);
    if (_endVelocity case final velocity?) {
      // Let go before the screen was even built: settle after its first frame.
      WidgetsBinding.instance.addPostFrameCallback((_) => onEnd(velocity));
    }
  }
}

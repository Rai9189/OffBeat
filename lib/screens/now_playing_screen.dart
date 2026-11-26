import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/player_provider.dart';
import '../widgets/cover_backdrop.dart';
import '../widgets/now_playing_view.dart';

/// Full-screen player, opened from the mini player. It slides up from the
/// bottom and goes back down the same way: with the ⌄ button, Back, or by
/// dragging it down.
class NowPlayingScreen extends StatefulWidget {
  const NowPlayingScreen({super.key, this.pull});

  /// Set when a finger is pulling the screen up from the mini player: it
  /// starts below the screen and follows the finger instead of sliding in.
  final NowPlayingPull? pull;

  static Route<void> route({NowPlayingPull? pull}) {
    return PageRouteBuilder<void>(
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

  @override
  Widget build(BuildContext context) {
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
            actions: const [NowPlayingActions()],
          ),
          body: const Stack(
            children: [
              Positioned.fill(child: _CoverBackdrop()),
              SafeArea(child: NowPlayingView()),
            ],
          ),
        ),
      ),
    );
  }
}

/// The playing song's cover, blurred behind the whole screen, so the page
/// takes on the album's look.
class _CoverBackdrop extends ConsumerWidget {
  const _CoverBackdrop();

  @override
  Widget build(BuildContext context, WidgetRef ref) => CoverBackdrop(
    coverPath: ref.watch(currentSongProvider).value?.coverPath,
    fullScreen: true,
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

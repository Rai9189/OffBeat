import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import '../widgets/now_playing_view.dart';

/// Full-screen player, opened from the mini player. It slides up from the
/// bottom and goes back down the same way: with the ⌄ button, Back, or by
/// dragging it down.
class NowPlayingScreen extends StatefulWidget {
  const NowPlayingScreen({super.key});

  static Route<void> route() {
    return PageRouteBuilder<void>(
      // The screen below shows while Now Playing is dragged down.
      opaque: false,
      transitionDuration: const Duration(milliseconds: 350),
      reverseTransitionDuration: const Duration(milliseconds: 300),
      pageBuilder: (_, _, _) => const NowPlayingScreen(),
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
  void dispose() {
    _drag.dispose();
    super.dispose();
  }

  void _onDragUpdate(DragUpdateDetails details) {
    // Follows the finger 1:1; it can't go above its resting place.
    _drag.value = (_drag.value + details.delta.dy).clamp(0, double.infinity);
  }

  void _onDragEnd(DragEndDetails details) {
    final velocity = details.velocity.pixelsPerSecond.dy;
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
          appBar: AppBar(
            leading: IconButton(
              tooltip: 'Close',
              icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 32),
              onPressed: () => Navigator.of(context).pop(),
            ),
            title: const Text('Now Playing'),
            centerTitle: true,
            actions: const [NowPlayingActions()],
          ),
          body: const SafeArea(child: NowPlayingView()),
        ),
      ),
    );
  }
}

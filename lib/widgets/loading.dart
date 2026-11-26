import 'package:flutter/material.dart';

import '../core/theme.dart';

/// A grey block where content is about to appear, pulsing gently. Still
/// when the phone asks for less motion.
class Skeleton extends StatefulWidget {
  const Skeleton({super.key, this.width, this.height, this.radius});

  final double? width, height;
  final double? radius;

  @override
  State<Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<Skeleton>
    with SingleTickerProviderStateMixin {
  late final _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
    lowerBound: 0.5,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _pulse.value = 0.75;
    } else if (!_pulse.isAnimating) {
      _pulse.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: _pulse,
    child: Container(
      width: widget.width,
      height: widget.height,
      decoration: BoxDecoration(
        color: context.colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(widget.radius ?? Radii.small / 2),
      ),
    ),
  );
}

/// A spinner that only shows after [delay], so a load that is over in a
/// moment doesn't flash one.
class DelayedSpinner extends StatefulWidget {
  const DelayedSpinner({
    super.key,
    this.delay = const Duration(milliseconds: 300),
  });

  final Duration delay;

  @override
  State<DelayedSpinner> createState() => _DelayedSpinnerState();
}

class _DelayedSpinnerState extends State<DelayedSpinner> {
  // Made once, so a rebuild doesn't start the wait over.
  late final _wait = Future<void>.delayed(widget.delay);

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _wait,
    builder: (context, snapshot) => Center(
      child: snapshot.connectionState == ConnectionState.done
          ? const CircularProgressIndicator()
          : null,
    ),
  );
}

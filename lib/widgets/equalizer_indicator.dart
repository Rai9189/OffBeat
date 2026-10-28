import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Three small bars, like the logo. They bounce while music plays and rest
/// when paused.
class EqualizerIndicator extends StatefulWidget {
  const EqualizerIndicator({
    super.key,
    required this.animating,
    this.size = 20,
    this.color,
  });

  final bool animating;
  final double size;

  /// Defaults to the theme's primary color.
  final Color? color;

  @override
  State<EqualizerIndicator> createState() => _EqualizerIndicatorState();
}

class _EqualizerIndicatorState extends State<EqualizerIndicator>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(EqualizerIndicator oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  /// Bounces while playing, unless the phone's "Remove animations" is on.
  void _sync() {
    final bounce = widget.animating && !MediaQuery.disableAnimationsOf(context);
    if (bounce && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!bounce && _controller.isAnimating) {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.color ?? Theme.of(context).colorScheme.primary;
    return Semantics(
      label: widget.animating ? 'Playing' : 'Paused',
      child: SizedBox.square(
        dimension: widget.size,
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) => CustomPaint(
            painter: _BarsPainter(
              progress: _controller.value,
              animating: _controller.isAnimating,
              color: color,
            ),
          ),
        ),
      ),
    );
  }
}

class _BarsPainter extends CustomPainter {
  _BarsPainter({
    required this.progress,
    required this.animating,
    required this.color,
  });

  final double progress;
  final bool animating;
  final Color color;

  // Resting heights, same rhythm as the logo (middle bar is the tallest).
  static const _rest = [0.45, 0.9, 0.6];
  static const _phase = [0.0, 0.33, 0.66];

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    final barWidth = size.width / 5;
    for (var i = 0; i < 3; i++) {
      final wave = math.sin((progress + _phase[i]) * 2 * math.pi);
      final height = animating
          ? size.height * (0.55 + 0.4 * wave.abs())
          : size.height * _rest[i];
      final left = barWidth * (i * 2);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(left, size.height - height, barWidth, height),
          Radius.circular(barWidth / 2),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_BarsPainter old) =>
      old.progress != progress ||
      old.animating != animating ||
      old.color != color;
}

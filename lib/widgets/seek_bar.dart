import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../core/utils/format_duration.dart';

/// Draggable progress bar with elapsed time and total duration.
class SeekBar extends StatefulWidget {
  const SeekBar({
    super.key,
    required this.position,
    required this.duration,
    required this.onSeek,
    this.inline = false,
  });

  final Duration position;
  final Duration duration;
  final ValueChanged<Duration> onSeek;

  /// Times on either side of the bar instead of under it (player bar).
  final bool inline;

  @override
  State<SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<SeekBar> {
  /// Slider value while the user is dragging, so the thumb does not jump
  /// back to the playing position mid-drag.
  double? _dragValue;

  /// The right-hand time shows what is left; a tap switches to the length.
  bool _showRemaining = true;

  @override
  Widget build(BuildContext context) {
    final max = widget.duration.inMilliseconds.toDouble();
    final value = (_dragValue ?? widget.position.inMilliseconds.toDouble())
        .clamp(0.0, max > 0 ? max : 0.0);
    final timeStyle = Theme.of(context).textTheme.bodySmall?.copyWith(
      color: context.colors.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final remaining = widget.duration - Duration(milliseconds: value.round());

    // Thin while playing, thicker under the finger.
    final slider = TweenAnimationBuilder<double>(
      tween: Tween(end: _dragValue == null ? 0 : 1),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 150),
      curve: Curves.easeOut,
      builder: (context, t, child) => SliderTheme(
        data: SliderTheme.of(context).copyWith(
          trackHeight: 4 + 6 * t,
          thumbShape: RoundSliderThumbShape(enabledThumbRadius: 6 + 4 * t),
        ),
        child: child!,
      ),
      child: Slider(
        value: value,
        max: max > 0 ? max : 1,
        onChangeStart: (v) => setState(() => _dragValue = v),
        onChanged: max > 0 ? (v) => setState(() => _dragValue = v) : null,
        onChangeEnd: (v) {
          widget.onSeek(Duration(milliseconds: v.round()));
          setState(() => _dragValue = null);
        },
      ),
    );
    final elapsed = Text(
      formatDuration(Duration(milliseconds: value.round())),
      style: timeStyle,
    );
    final end = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => setState(() => _showRemaining = !_showRemaining),
      child: Text(
        _showRemaining
            ? '-${formatDuration(remaining)}'
            : formatDuration(widget.duration),
        style: timeStyle,
      ),
    );

    if (widget.inline) {
      return Row(
        children: [
          elapsed,
          Expanded(child: slider),
          end,
        ],
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        slider,
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [elapsed, end],
          ),
        ),
      ],
    );
  }
}

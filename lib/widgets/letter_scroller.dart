import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/theme.dart';

/// The letters down the strip, in list order.
const stripLetters = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ#';

/// Wraps a scrolling list with an A–Z and # strip on the right edge. The
/// strip shows while the list scrolls and fades out shortly after; touching
/// or dragging along it calls [onLetter] and shows the letter big.
class LetterScroller extends StatefulWidget {
  const LetterScroller({
    super.key,
    required this.child,
    required this.onLetter,
    this.top = 0,
  });

  final Widget child;
  final ValueChanged<String> onLetter;

  /// Space above the strip, e.g. for a pinned top bar.
  final double top;

  @override
  State<LetterScroller> createState() => _LetterScrollerState();
}

class _LetterScrollerState extends State<LetterScroller> {
  bool _visible = false;

  /// The letter under the finger, while touching the strip.
  String? _touched;
  Timer? _hide;

  @override
  void dispose() {
    _hide?.cancel();
    super.dispose();
  }

  void _show() {
    _hide?.cancel();
    if (!_visible) setState(() => _visible = true);
  }

  void _hideSoon() {
    _hide?.cancel();
    _hide = Timer(const Duration(milliseconds: 800), () {
      if (mounted && _touched == null) setState(() => _visible = false);
    });
  }

  void _touch(Offset position, double height) {
    final index = (position.dy / height * stripLetters.length).floor().clamp(
      0,
      stripLetters.length - 1,
    );
    final letter = stripLetters[index];
    if (letter == _touched) return;
    HapticFeedback.selectionClick();
    setState(() => _touched = letter);
    widget.onLetter(letter);
  }

  /// The room below the strip, see [build].
  double _bottom = 0;

  void _release() {
    setState(() => _touched = null);
    _hideSoon();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final fade = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 200);
    // Stays where it is when the tab bar folds while scrolling: the room
    // kept below is the most the bar ever took, not what it takes now.
    final bottom = MediaQuery.paddingOf(context).bottom;
    if (bottom > _bottom) _bottom = bottom;

    return Stack(
      children: [
        NotificationListener<ScrollNotification>(
          onNotification: (notification) {
            // Only the list itself, not lists inside it.
            if (notification.depth > 0) return false;
            if (notification is ScrollUpdateNotification) _show();
            if (notification is ScrollEndNotification && _touched == null) {
              _hideSoon();
            }
            return false;
          },
          child: widget.child,
        ),
        Positioned(
          top: widget.top + 8,
          // Above the floating mini player and tab bar.
          bottom: _bottom + 16,
          right: 0,
          // Wider than the strip looks, so it's easy to hit with a thumb.
          width: 28,
          child: IgnorePointer(
            // Hidden, it must not catch taps meant for the ⋮ buttons.
            ignoring: !_visible,
            child: AnimatedOpacity(
              opacity: _visible ? 1 : 0,
              duration: fade,
              // Short, slim and low on the screen, within reach of the thumb.
              child: Align(
                alignment: Alignment.bottomCenter,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: stripLetters.length * 13.0,
                  ),
                  child: LayoutBuilder(
                    builder: (context, constraints) => GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onVerticalDragDown: (details) =>
                          _touch(details.localPosition, constraints.maxHeight),
                      onVerticalDragUpdate: (details) =>
                          _touch(details.localPosition, constraints.maxHeight),
                      onVerticalDragEnd: (_) => _release(),
                      onVerticalDragCancel: _release,
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: Container(
                          width: 14,
                          margin: const EdgeInsets.only(right: 4),
                          decoration: BoxDecoration(
                            color: colors.surfaceContainerHigh.withValues(
                              alpha: 0.35,
                            ),
                            borderRadius: BorderRadius.circular(7),
                          ),
                          child: Column(
                            children: [
                              for (final letter in stripLetters.split(''))
                                Expanded(
                                  child: Center(
                                    child: FittedBox(
                                      child: Text(
                                        letter,
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w600,
                                          color: letter == _touched
                                              ? colors.primary
                                              : colors.onSurfaceVariant,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        // The touched letter, big in the middle.
        if (_touched case final letter?) Center(child: LetterBubble(letter)),
      ],
    );
  }
}

/// A letter shown big in the middle of a list: the one jumped to on the
/// strip, or the one at the top while the laptop's scroll bar is dragged.
class LetterBubble extends StatelessWidget {
  const LetterBubble(this.letter, {super.key});

  final String letter;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return IgnorePointer(
      child: Container(
        width: 88,
        height: 88,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: colors.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(Radii.large),
        ),
        child: Text(
          letter,
          style: TextStyle(
            fontSize: 44,
            fontWeight: FontWeight.w800,
            color: colors.primary,
          ),
        ),
      ),
    );
  }
}

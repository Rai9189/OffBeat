import 'dart:async';

import 'package:flutter/material.dart';

import '../core/theme.dart';

/// A short message at the bottom (the theme's dark pill), shown with
/// `ScaffoldMessenger.showSnackBar(toast(...))`.
///
/// Flutter's own snack bar vanishes in about 50 ms and can only be swiped
/// one way. This one drops and fades out on its own just before its time is
/// up, and can be swiped left, right or down. One with an action (Undo)
/// stays twice as long, so there is time to reach for it.
SnackBar toast(
  String message, {
  String? actionLabel,
  VoidCallback? onAction,
  Duration? duration,
}) => _toast(
  message,
  actionLabel,
  onAction,
  duration ?? Duration(seconds: actionLabel == null ? 4 : 8),
);

SnackBar _toast(
  String message,
  String? actionLabel,
  VoidCallback? onAction,
  Duration duration,
) => SnackBar(
  duration: duration,
  // The pill is drawn by _Toast; the snack bar itself is only its slot,
  // and still handles the swipe down.
  backgroundColor: Colors.transparent,
  elevation: 0,
  padding: EdgeInsets.zero,
  shape: const RoundedRectangleBorder(),
  clipBehavior: Clip.none,
  content: _Toast(
    message: message,
    actionLabel: actionLabel,
    onAction: onAction,
    duration: duration,
  ),
);

/// Shows [message] in place of the toast on screen, unless that one
/// offers an action (Undo, Allow) and this one doesn't: then it waits its
/// turn, so the action can still be tapped. For messages nobody asked for
/// right then, like a song skipped in the background.
void showToast(
  ScaffoldMessengerState messenger,
  String message, {
  String? actionLabel,
  VoidCallback? onAction,
}) {
  if (actionLabel != null || _ToastState._withAction == 0) {
    messenger.hideCurrentSnackBar();
  }
  messenger.showSnackBar(
    toast(message, actionLabel: actionLabel, onAction: onAction),
  );
}

class _Toast extends StatefulWidget {
  const _Toast({
    required this.message,
    required this.actionLabel,
    required this.onAction,
    required this.duration,
  });

  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;
  final Duration duration;

  @override
  State<_Toast> createState() => _ToastState();
}

class _ToastState extends State<_Toast> with SingleTickerProviderStateMixin {
  static const _exit = Duration(milliseconds: 220);

  /// Toasts with an action button on screen now.
  static var _withAction = 0;

  late final _out = AnimationController(vsync: this, duration: _exit);
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    if (widget.actionLabel != null) _withAction++;
    // The snack bar's own clock starts once it has slid in (~250 ms), so
    // leaving at `duration` still ends before it would cut the pill off.
    _timer = Timer(widget.duration, _leave);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // With TalkBack on, snack bars wait for the user; so does this.
    if (MediaQuery.accessibleNavigationOf(context)) _timer?.cancel();
  }

  @override
  void dispose() {
    if (widget.actionLabel != null) _withAction--;
    _timer?.cancel();
    _out.dispose();
    super.dispose();
  }

  Future<void> _leave() async {
    _timer?.cancel();
    if (!mounted) return;
    _out.duration = context.motion(_exit);
    await _out.forward();
    if (mounted) ScaffoldMessenger.maybeOf(context)?.removeCurrentSnackBar();
  }

  void _remove() => ScaffoldMessenger.maybeOf(context)?.removeCurrentSnackBar();

  @override
  Widget build(BuildContext context) {
    final theme = SnackBarTheme.of(context);
    final fade = CurvedAnimation(parent: _out, curve: Curves.easeIn);
    final label = widget.actionLabel;
    return Dismissible(
      key: const ValueKey('toast'),
      direction: DismissDirection.horizontal,
      resizeDuration: null,
      onDismissed: (_) => _remove(),
      child: SlideTransition(
        position: Tween(
          begin: Offset.zero,
          end: const Offset(0, 0.35),
        ).animate(fade),
        child: FadeTransition(
          opacity: ReverseAnimation(fade),
          child: DecoratedBox(
            decoration: ShapeDecoration(
              color: theme.backgroundColor,
              shape: theme.shape ?? const StadiumBorder(),
            ),
            child: Padding(
              padding: EdgeInsets.fromLTRB(20, 4, label == null ? 20 : 8, 4),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Row(
                  children: [
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Text(
                          widget.message,
                          style: theme.contentTextStyle,
                        ),
                      ),
                    ),
                    if (label != null)
                      TextButton(
                        style: TextButton.styleFrom(
                          foregroundColor: theme.actionTextColor,
                        ),
                        onPressed: () {
                          widget.onAction?.call();
                          _leave();
                        },
                        child: Text(label),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

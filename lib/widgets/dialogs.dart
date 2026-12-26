import 'package:flutter/material.dart';

import '../core/theme.dart';
import 'glass.dart';

/// Asks for a name (e.g. for a playlist). Returns null when cancelled or
/// when the name is empty.
Future<String?> showNameDialog(
  BuildContext context, {
  required String title,
  String initialName = '',
  String confirmLabel = 'Save',
  String hint = 'Name',
}) async {
  final name = await showDialog<String>(
    context: context,
    builder: (context) => _NameDialog(
      title: title,
      initialName: initialName,
      confirmLabel: confirmLabel,
      hint: hint,
    ),
  );
  final trimmed = name?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}

/// Owns its text controller, so the controller is only disposed once the
/// dialog has finished closing (showDialog returns before the exit animation
/// ends, while the TextField still uses it).
class _NameDialog extends StatefulWidget {
  const _NameDialog({
    required this.title,
    required this.initialName,
    required this.confirmLabel,
    required this.hint,
  });

  final String title;
  final String initialName;
  final String confirmLabel;
  final String hint;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _controller = TextEditingController(text: widget.initialName);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GlassAlert(
      title: widget.title,
      content: TextField(
        controller: _controller,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(hintText: widget.hint),
        onSubmitted: (value) => Navigator.of(context).pop(value),
      ),
      actions: [
        GlassAlertAction(
          widget.confirmLabel,
          bold: true,
          onTap: () => Navigator.of(context).pop(_controller.text),
        ),
        GlassAlertAction('Cancel', onTap: () => Navigator.of(context).pop()),
      ],
    );
  }
}

/// While pairing two devices: whether [device] shows this [number] too.
/// Closes by itself, as a no, when the other side has [gone].
Future<bool> showPairDialog(
  BuildContext context, {
  required String device,
  required String number,
  required Future<void> gone,
}) async =>
    await showDialog<bool>(
      context: context,
      // Only an answer closes it, not a tap beside it.
      barrierDismissible: false,
      builder: (_) => _PairDialog(device: device, number: number, gone: gone),
    ) ??
    false;

class _PairDialog extends StatefulWidget {
  const _PairDialog({
    required this.device,
    required this.number,
    required this.gone,
  });

  final String device;
  final String number;
  final Future<void> gone;

  @override
  State<_PairDialog> createState() => _PairDialogState();
}

class _PairDialogState extends State<_PairDialog> {
  bool _answered = false;

  @override
  void initState() {
    super.initState();
    widget.gone.then((_) {
      if (mounted) _answer(false);
    });
  }

  void _answer(bool same) {
    if (_answered) return;
    _answered = true;
    Navigator.of(context).pop(same);
  }

  @override
  Widget build(BuildContext context) => GlassAlert(
    title: 'Pair with ${widget.device}?',
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        FittedBox(
          child: Text(
            '${widget.number.substring(0, 3)} ${widget.number.substring(3)}',
            // Digit by digit, not "four hundred eighty-two thousand".
            semanticsLabel: widget.number.split('').join(' '),
            style: Theme.of(context).textTheme.displaySmall?.copyWith(
              fontWeight: FontWeight.w800,
              color: context.colors.primary,
              letterSpacing: 4,
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          'Look at ${widget.device}: does it show the same number? If not, '
          'something is in between, so say no.',
          textAlign: TextAlign.center,
        ),
      ],
    ),
    actions: [
      GlassAlertAction('Same number', bold: true, onTap: () => _answer(true)),
      GlassAlertAction('No', onTap: () => _answer(false)),
    ],
  );
}

/// Yes/no question for destructive actions. Returns true when confirmed.
Future<bool> showConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'Delete',
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => GlassAlert(
      title: title,
      content: Text(message),
      actions: [
        // These questions are all about removing something: in red.
        GlassAlertAction(
          confirmLabel,
          destructive: true,
          onTap: () => Navigator.of(context).pop(true),
        ),
        GlassAlertAction(
          'Cancel',
          bold: true,
          onTap: () => Navigator.of(context).pop(false),
        ),
      ],
    ),
  );
  return confirmed ?? false;
}

/// The title at the top of a bottom sheet, the same size and place in
/// every sheet. [padding] is for sheets whose content is already inset.
class SheetTitle extends StatelessWidget {
  const SheetTitle(
    this.title, {
    super.key,
    this.subtitle,
    this.trailing,
    this.padding = const EdgeInsets.fromLTRB(16, 0, 16, 8),
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: padding,
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // A long name (a 300-letter playlist) stays two lines.
                Text(
                  title,
                  style: textTheme.titleLarge,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                if (subtitle case final subtitle?)
                  Text(
                    subtitle,
                    style: textTheme.bodyMedium?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// One button of a [GlassAlert].
class GlassAlertAction {
  const GlassAlertAction(
    this.label, {
    required this.onTap,
    this.destructive = false,
    this.bold = false,
  });

  final String label;
  final VoidCallback onTap;

  /// Removes something: drawn in red.
  final bool destructive;

  /// The safe or expected choice.
  final bool bold;
}

/// A question in a frosted card, the same glass as the menus: title and
/// message centered, then one full-width button per row.
class GlassAlert extends StatelessWidget {
  const GlassAlert({
    super.key,
    required this.title,
    required this.actions,
    this.content,
    this.onClose,
  });

  final String title;
  final Widget? content;
  final List<GlassAlertAction> actions;

  /// Shows an X in the corner that calls this.
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final rule = Divider(
      height: 1,
      color: colors.onSurface.withValues(alpha: 0.1),
    );
    return Center(
      child: Padding(
        // Stays clear of the keyboard while typing a name.
        padding: EdgeInsets.fromLTRB(
          32,
          24,
          32,
          24 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 300),
          child: Material(
            type: MaterialType.transparency,
            child: Glass(
              color: colors.glassRaised,
              borderRadius: BorderRadius.circular(Radii.large),
              outlined: true,
              // Inside the glass, so the buttons show their tap.
              child: Material(
                type: MaterialType.transparency,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (onClose case final onClose?)
                      Align(
                        alignment: Alignment.centerRight,
                        child: IconButton(
                          tooltip: 'Close',
                          icon: const Icon(Icons.close_rounded, size: 20),
                          color: colors.onSurfaceVariant,
                          onPressed: onClose,
                        ),
                      ),
                    // Scrolls when big text leaves no room for the buttons.
                    Flexible(
                      child: SingleChildScrollView(
                        child: Padding(
                          padding: EdgeInsets.fromLTRB(
                            20,
                            onClose == null ? 20 : 0,
                            20,
                            16,
                          ),
                          child: Column(
                            children: [
                              Text(
                                title,
                                textAlign: TextAlign.center,
                                style: textTheme.titleMedium,
                              ),
                              if (content case final content?) ...[
                                const SizedBox(height: 8),
                                DefaultTextStyle.merge(
                                  textAlign: TextAlign.center,
                                  style: textTheme.bodyMedium?.copyWith(
                                    color: colors.onSurfaceVariant,
                                  ),
                                  child: content,
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                    for (final action in actions) ...[
                      rule,
                      InkWell(
                        onTap: action.onTap,
                        child: SizedBox(
                          height: 48,
                          child: Center(
                            child: Text(
                              action.label,
                              style: textTheme.titleSmall?.copyWith(
                                color: action.destructive
                                    ? colors.error
                                    : colors.primary,
                                fontWeight: action.bold
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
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

/// One row of [showActionSheet].
typedef SheetAction = ({
  IconData icon,
  String label,
  VoidCallback? onTap,
  bool destructive,
});

/// A glass sheet of actions, like a song's ⋮ menu: the sheet closes, then
/// the tapped action runs. Destructive ones (delete) are red.
Future<void> showActionSheet(
  BuildContext context, {
  required String title,
  String? subtitle,
  required List<SheetAction> actions,
}) => showGlassSheet<void>(
  context: context,
  builder: (sheetContext) {
    final colors = Theme.of(sheetContext).colorScheme;
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SheetTitle(title, subtitle: subtitle),
          for (final action in actions)
            ListTile(
              leading: Icon(action.icon),
              iconColor: action.destructive ? colors.error : null,
              textColor: action.destructive ? colors.error : null,
              title: Text(action.label),
              enabled: action.onTap != null,
              onTap: () {
                Navigator.of(sheetContext).pop();
                action.onTap!();
              },
            ),
          const SizedBox(height: 8),
        ],
      ),
    );
  },
);

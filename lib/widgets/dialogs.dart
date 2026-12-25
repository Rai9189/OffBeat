import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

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
  int? pinLength,
}) async {
  final name = await showDialog<String>(
    context: context,
    builder: (context) => _NameDialog(
      title: title,
      initialName: initialName,
      confirmLabel: confirmLabel,
      hint: hint,
      pinLength: pinLength,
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
    this.pinLength,
  });

  final String title;
  final String initialName;
  final String confirmLabel;
  final String hint;

  /// A PIN of this many digits instead of a name: number pad, digits only,
  /// and done as soon as the last digit is typed.
  final int? pinLength;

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
    final pin = widget.pinLength;
    return GlassAlert(
      title: widget.title,
      content: TextField(
        controller: _controller,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        keyboardType: pin == null ? null : TextInputType.number,
        inputFormatters: pin == null
            ? null
            : [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(pin),
              ],
        textAlign: pin == null ? TextAlign.start : TextAlign.center,
        style: pin == null
            ? null
            : Theme.of(context).textTheme.headlineSmall
                  ?.copyWith(letterSpacing: 12),
        decoration: InputDecoration(hintText: widget.hint),
        onChanged: (value) {
          if (pin != null && value.length == pin) {
            Navigator.of(context).pop(value);
          }
        },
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

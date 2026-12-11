import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'dialogs.dart';
import 'toast.dart';

/// The technical story behind an error message, to copy and send on.
Future<void> showProblemDetails(BuildContext context, String details) =>
    showDialog<void>(
      context: context,
      builder: (dialogContext) => GlassAlert(
        title: 'Details',
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 260),
          child: SingleChildScrollView(
            child: SelectableText(
              details,
              textAlign: TextAlign.start,
              style: Theme.of(dialogContext).textTheme.bodySmall,
            ),
          ),
        ),
        actions: [
          GlassAlertAction(
            'Copy',
            bold: true,
            onTap: () {
              Clipboard.setData(ClipboardData(text: details));
              Navigator.of(dialogContext).pop();
              showToast(ScaffoldMessenger.of(context), 'Copied');
            },
          ),
          GlassAlertAction(
            'Close',
            onTap: () => Navigator.of(dialogContext).pop(),
          ),
        ],
      ),
    );

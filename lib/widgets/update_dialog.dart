import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme.dart';
import '../providers/power_provider.dart';
import '../providers/update_provider.dart';
import '../services/audio_permission.dart';
import '../services/updater.dart';
import 'dialogs.dart';
import 'player_shortcuts.dart' show pagesNavigatorKey;
import 'toast.dart';

/// Whether the pop-up is open, so it isn't opened twice, and says itself
/// what a toast would.
bool _open = false;

/// Tells of a newer OffBeat on the main screen ([context], from its
/// build): a pop-up, or a short message when pop-ups are off. News that
/// comes at a bad time waits until the app is opened again.
void listenForUpdates(BuildContext context, WidgetRef ref) {
  // Kept going, so it is known when news comes.
  ref.listen(playingProvider, (_, _) {});
  ref.listen(updateProvider, (before, update) {
    final notifier = ref.read(updateProvider.notifier);
    void say(String message, {bool see = true}) => showToast(
      ScaffoldMessenger.of(context),
      message,
      actionLabel: see ? 'See' : null,
      onAction: see
          ? () {
              if (context.mounted) showUpdate(context, ref);
            }
          : null,
    );

    if (update.notice case final notice?) {
      notifier.noticeShown();
      say(notice, see: false);
      return;
    }
    final newer = update.newer;
    if (newer == null || update.checking || _open) return;
    // A download that went on behind a closed pop-up.
    if (before?.step == UpdateStep.downloading) {
      if (update.step == UpdateStep.ready) {
        say('OffBeat ${newer.version} is ready to install');
      } else if (update.step == UpdateStep.none && update.trouble != null) {
        say(update.trouble!);
      }
    }
    // Not over another page, such as a song being edited.
    if (ModalRoute.isCurrentOf(context) == false ||
        (pagesNavigatorKey.currentState?.canPop() ?? false)) {
      return;
    }
    if (update.popupDue) {
      // Nor over the music's buttons while they may be wanted.
      if (!ref.read(playingProvider)) showUpdate(context, ref);
    } else if (update.messageDue) {
      notifier.told();
      say('OffBeat ${newer.version} is available');
    }
  });
}

/// The pop-up about the newer version: what's new, then Update, its
/// download and the install. Closing it before Update is Later; after, the
/// download goes on.
Future<void> showUpdate(BuildContext context, WidgetRef ref) async {
  if (_open || ref.read(updateProvider).newer == null) return;
  final notifier = ref.read(updateProvider.notifier);
  _open = true;
  try {
    await showDialog<void>(
      context: context,
      builder: (_) => const _UpdateDialog(),
    );
  } finally {
    _open = false;
  }
  await notifier.later();
}

String _mb(num bytes) => '${(bytes / (1 << 20)).round()}';

class _UpdateDialog extends ConsumerWidget {
  const _UpdateDialog();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final update = ref.watch(updateProvider);
    final notifier = ref.read(updateProvider.notifier);
    final release = update.newer;
    if (release == null) return const SizedBox.shrink();
    final file = release.file;
    void close() => Navigator.of(context).pop();
    void openPage() {
      close();
      openUrl(releasesPage);
    }

    final trouble = update.trouble;
    final (
      String? status,
      List<GlassAlertAction> actions,
    ) = switch (update.step) {
      UpdateStep.none => (
        file == null ? null : 'Download: ${_mb(file.bytes)} MB',
        [
          GlassAlertAction(
            trouble == null ? 'Update' : 'Try again',
            bold: true,
            onTap: file == null ? openPage : notifier.download,
          ),
          if (trouble != null)
            GlassAlertAction('Open its page', onTap: openPage),
          GlassAlertAction('Later', onTap: close),
        ],
      ),
      UpdateStep.downloading => (
        file == null
            ? 'Downloading…'
            : 'Downloading ${_mb(file.bytes * update.progress)} of '
                  '${_mb(file.bytes)} MB',
        [
          GlassAlertAction('Hide', bold: true, onTap: close),
          GlassAlertAction('Cancel', onTap: notifier.cancel),
        ],
      ),
      UpdateStep.ready => (
        Platform.isWindows
            ? 'Ready. OffBeat closes and opens again by itself.'
            : 'Ready. Android asks before it installs.',
        [
          GlassAlertAction(
            Platform.isWindows ? 'Restart now' : 'Install',
            bold: true,
            onTap: notifier.install,
          ),
          if (trouble != null)
            GlassAlertAction('Open its page', onTap: openPage),
          GlassAlertAction('Later', onTap: close),
        ],
      ),
      UpdateStep.installing => ('Getting ready…', const <GlassAlertAction>[]),
    };

    return GlassAlert(
      title: 'OffBeat ${release.version} is available',
      onClose: close,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.35,
            ),
            child: SingleChildScrollView(child: _Notes(release.notes)),
          ),
          if (status != null) ...[
            const SizedBox(height: 16),
            Text(status, style: Theme.of(context).textTheme.bodySmall),
          ],
          if (update.step == UpdateStep.downloading ||
              update.step == UpdateStep.installing) ...[
            const SizedBox(height: 8),
            LinearProgressIndicator(
              value: update.step == UpdateStep.downloading
                  ? update.progress
                  : null,
              borderRadius: BorderRadius.circular(Radii.pill),
            ),
          ],
          if (trouble != null) ...[
            const SizedBox(height: 8),
            Text(trouble, style: TextStyle(color: context.colors.error)),
          ],
        ],
      ),
      actions: actions,
    );
  }
}

/// A release's notes, as headings and points.
class _Notes extends StatelessWidget {
  const _Notes(this.notes);

  final String notes;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final line in noteLines(notes))
        Padding(
          padding: EdgeInsets.only(top: line.heading ? 12 : 4),
          child: Text(
            line.bullet ? '•  ${line.text}' : line.text,
            textAlign: TextAlign.start,
            style: line.heading
                ? TextStyle(
                    color: context.colors.onSurface,
                    fontWeight: FontWeight.w600,
                  )
                : null,
          ),
        ),
    ],
  );
}

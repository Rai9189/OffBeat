import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/app_info.dart';
import '../core/utils/friendly_error.dart';
import '../core/utils/problem_log.dart';
import '../services/audio_permission.dart';
import '../services/update_install.dart';
import '../services/updater.dart';
import 'database_provider.dart';

/// Asks GitHub for the newest version; replaced in tests.
final latestReleaseProvider = Provider<Future<Release> Function()>(
  (ref) => fetchLatestRelease,
);

/// Downloads and installs new versions.
final updateInstallerProvider = FutureProvider<UpdateInstaller>(
  (ref) async => UpdateInstaller(
    p.join((await getApplicationCacheDirectory()).path, 'updates'),
  ),
);

/// Ends the app, so the update can take its place; replaced in tests.
final quitForUpdateProvider = Provider<Future<void> Function()>(
  (ref) => quitApp,
);

/// The time now; replaced in tests.
final updateClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

/// A newer OffBeat: looked for once a day, and when asked on About.
final updateProvider = NotifierProvider<UpdateNotifier, UpdateState>(
  UpdateNotifier.new,
);

/// How far an update the user asked for is.
enum UpdateStep { none, downloading, ready, installing }

class UpdateState {
  const UpdateState({
    this.popup = true,
    this.newer,
    this.later = false,
    this.told = false,
    this.checkedAt,
    this.checking = false,
    this.problem,
    this.step = UpdateStep.none,
    this.progress = 0,
    this.trouble,
    this.notice,
  });

  /// Tell with a pop-up rather than a short message.
  final bool popup;

  /// The newer version, or null when this is the newest known.
  final Release? newer;

  /// The user pressed Later on [newer], not long ago.
  final bool later;

  /// The short message about [newer] was shown.
  final bool told;

  /// When GitHub last answered.
  final DateTime? checkedAt;
  final bool checking;

  /// Why the check the user asked for failed.
  final String? problem;

  final UpdateStep step;

  /// Of the download, 0 to 1.
  final double progress;

  /// Why downloading or installing failed.
  final String? trouble;

  /// How the last install went, to tell once.
  final String? notice;

  /// Whether the pop-up should show; every few days until updated.
  bool get popupDue =>
      popup && newer != null && !later && step == UpdateStep.none;

  /// Whether the short message should show; once for each version.
  bool get messageDue =>
      !popup && newer != null && !told && step == UpdateStep.none;
}

class UpdateNotifier extends Notifier<UpdateState> {
  static const _every = Duration(days: 1);
  static const _laterFor = Duration(days: 3);

  /// After a failed look (offline), the wait before trying again.
  static const _retry = Duration(hours: 1);

  bool _popup = true;
  Release? _latest;
  DateTime? _checkedAt;
  DateTime? _triedAt;
  String? _laterVersion;
  DateTime? _laterUntil;
  String? _toldVersion;
  Future<void>? _running;
  UpdateStep _step = UpdateStep.none;
  double _progress = 0;
  String? _trouble;
  String? _notice;
  CancelToken? _cancel;
  Future<void>? _download;
  late Future<void> _loaded;

  DateTime get _now => ref.read(updateClockProvider)();

  @override
  UpdateState build() {
    // The app can stay open for days: look again on coming back to it.
    final lifecycle = AppLifecycleListener(onResume: checkIfDue);
    ref.onDispose(lifecycle.dispose);
    _loaded = _load();
    unawaited(checkIfDue());
    return const UpdateState();
  }

  Future<void> _load() async {
    final settings = ref.read(settingsRepositoryProvider);
    final popup = await settings.getUpdatePopup();
    final raw = await settings.getUpdateCheck();
    if (!ref.mounted) return;
    _popup = popup;
    try {
      final saved = jsonDecode(raw ?? '{}') as Map<String, dynamic>;
      final version = saved['version'] as String?;
      _latest = version == null
          ? null
          : (
              version: version,
              notes: saved['notes'] as String? ?? '',
              file: switch (saved['file']) {
                {
                  'name': final String name,
                  'url': final String url,
                  'bytes': final int bytes,
                  'sha256': final String sha256,
                } =>
                  (name: name, url: url, bytes: bytes, sha256: sha256),
                _ => null,
              },
            );
      _checkedAt = _time(saved['checkedAt']);
      _laterVersion = saved['laterVersion'] as String?;
      _laterUntil = _time(saved['laterUntil']);
      _toldVersion = saved['toldVersion'] as String?;
    } catch (_) {
      // Unreadable: as if never checked.
    }
    await _afterInstall();
  }

  /// Tells how the install before this start went, and tidies up after it.
  Future<void> _afterInstall() async {
    try {
      final installer = await ref.read(updateInstallerProvider.future);
      final result = await installer.takeResult();
      if (result != null) {
        if (result.isNotEmpty) await writeLog('Update failed: $result');
        _notice = result.isEmpty
            ? 'OffBeat is now version $appVersion'
            : "The update didn't work, so OffBeat $appVersion is back.";
      }
      // The script on Windows cleans up itself, and may still be at it.
      final latest = _latest;
      if (Platform.isAndroid &&
          (latest == null || !isNewer(latest.version, appVersion))) {
        await installer.clear();
      }
    } catch (error) {
      debugPrint('After the update: $error');
    }
  }

  static DateTime? _time(Object? ms) =>
      ms is int ? DateTime.fromMillisecondsSinceEpoch(ms) : null;

  /// Looks for a new version if that wasn't done today. Says nothing when
  /// it fails: nobody asked.
  Future<void> checkIfDue() async {
    await _loaded;
    if (!ref.mounted) return;
    _show(); // Later may have run out.
    if (_within(_checkedAt, _every) || _within(_triedAt, _retry)) return;
    await _check(asked: false);
  }

  /// Looks now, and says so when it fails (About).
  Future<void> checkNow() async {
    await _loaded;
    if (ref.mounted) await _check(asked: true);
  }

  Future<void> _check({required bool asked}) async {
    // One at a time; a tap during the daily look waits for that one.
    if (_running case final running?) {
      await running;
      if (!asked || !ref.mounted || _within(_checkedAt, _retry)) return;
    }
    await (_running = _fetch(asked: asked).whenComplete(() => _running = null));
  }

  Future<void> _fetch({required bool asked}) async {
    _triedAt = _now;
    _show(checking: true);
    try {
      final latest = await ref.read(latestReleaseProvider)();
      if (!ref.mounted) return;
      _latest = latest;
      _checkedAt = _now;
      _show();
      await _save();
    } catch (error) {
      if (!ref.mounted) return;
      _show(
        problem: asked
            ? failureMessage("Couldn't check for updates.", error)
            : null,
      );
    }
  }

  /// Puts the pop-up away for a few days; a version after this one shows
  /// at once.
  Future<void> later() async {
    _laterVersion = _latest?.version;
    _laterUntil = _now.add(_laterFor);
    _show();
    await _save();
  }

  /// The short message was shown, so it doesn't come again.
  Future<void> told() async {
    _toldVersion = _latest?.version;
    _show();
    await _save();
  }

  Future<void> setPopup(bool enabled) async {
    await _loaded;
    if (!ref.mounted) return;
    _popup = enabled;
    // About, where the switch is, already tells of the version known now.
    if (enabled) {
      _laterVersion = _latest?.version;
      _laterUntil = _now.add(_laterFor);
    } else {
      _toldVersion = _latest?.version;
    }
    _show();
    await ref.read(settingsRepositoryProvider).setUpdatePopup(enabled);
    if (ref.mounted) await _save();
  }

  /// Downloads the newest version; [install] puts it in place.
  Future<void> download() async {
    if (_step != UpdateStep.none) return;
    _to(UpdateStep.downloading);
    // One the user stopped may take a moment to end.
    await _download;
    if (!ref.mounted || _step != UpdateStep.downloading) return;
    await (_download = _get(_cancel = CancelToken()));
  }

  Future<void> _get(CancelToken cancel) async {
    try {
      // Asked again: what was found days ago may have been replaced.
      final latest = await ref.read(latestReleaseProvider)();
      if (!ref.mounted || cancel.cancelled) return;
      _latest = latest;
      final file = latest.file;
      if (!isNewer(latest.version, appVersion) || file == null) {
        throw const UpdateException('Get the new version from its page.');
      }
      final installer = await ref.read(updateInstallerProvider.future);
      await installer.download(
        file,
        cancel: cancel,
        progress: (progress) {
          if (!ref.mounted || cancel.cancelled) return;
          // Once per percent is enough to draw.
          if (progress < 1 && progress - _progress < 0.01) return;
          _progress = progress;
          _show();
        },
      );
      if (!ref.mounted || cancel.cancelled) return;
      _to(UpdateStep.ready);
      await _save();
    } catch (error) {
      if (!ref.mounted || cancel.cancelled) return;
      await writeLog('Update download: ${problemDetails(error)}');
      if (!ref.mounted) return;
      _to(
        UpdateStep.none,
        trouble: failureMessage("Couldn't get the update.", error),
      );
    }
  }

  /// Stops the download.
  void cancel() {
    if (_step != UpdateStep.downloading) return;
    _cancel?.cancelled = true;
    _to(UpdateStep.none);
  }

  /// Installs what [download] got. On Windows this ends the app.
  Future<void> install() async {
    final file = _latest?.file;
    if (_step != UpdateStep.ready || file == null) return;
    _to(UpdateStep.installing);
    try {
      final installer = await ref.read(updateInstallerProvider.future);
      final done = await installer.install(file);
      if (Platform.isWindows && done) {
        // Were it to fail, the pop-up would cover the message saying so.
        await later();
        await ref.read(quitForUpdateProvider)();
        return;
      }
      if (ref.mounted) _to(UpdateStep.ready);
    } catch (error) {
      await writeLog('Update install: ${problemDetails(error)}');
      if (!ref.mounted) return;
      _to(
        // Back to the start: a download that is fine is used again.
        UpdateStep.none,
        trouble: failureMessage("Couldn't install the update.", error),
      );
    }
  }

  void noticeShown() {
    _notice = null;
    _show();
  }

  void _to(UpdateStep step, {String? trouble}) {
    _step = step;
    _progress = 0;
    _trouble = trouble;
    _show();
  }

  /// Whether [time] is less than [span] ago. A time still to come (the
  /// clock was set back) doesn't count, or it would block for years.
  bool _within(DateTime? time, Duration span) {
    if (time == null) return false;
    final ago = _now.difference(time);
    return !ago.isNegative && ago < span;
  }

  void _show({bool checking = false, String? problem}) {
    final latest = _latest;
    final until = _laterUntil;
    state = UpdateState(
      popup: _popup,
      newer: latest != null && isNewer(latest.version, appVersion)
          ? latest
          : null,
      later:
          latest != null &&
          _laterVersion == latest.version &&
          until != null &&
          _now.isBefore(until),
      told: latest != null && _toldVersion == latest.version,
      checkedAt: _checkedAt,
      checking: checking,
      problem: problem,
      step: _step,
      progress: _progress,
      trouble: _trouble,
      notice: _notice,
    );
  }

  Future<void> _save() => ref
      .read(settingsRepositoryProvider)
      .setUpdateCheck(
        jsonEncode({
          'version': _latest?.version,
          'notes': _latest?.notes,
          if (_latest?.file case final file?)
            'file': {
              'name': file.name,
              'url': file.url,
              'bytes': file.bytes,
              'sha256': file.sha256,
            },
          'checkedAt': _checkedAt?.millisecondsSinceEpoch,
          'laterVersion': _laterVersion,
          'laterUntil': _laterUntil?.millisecondsSinceEpoch,
          'toldVersion': _toldVersion,
        }),
      );
}

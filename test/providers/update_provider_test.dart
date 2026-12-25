import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/providers/database_provider.dart';
import 'package:offbeat/providers/update_provider.dart';
import 'package:offbeat/services/storage/database.dart';
import 'package:offbeat/services/update_install.dart';
import 'package:offbeat/services/updater.dart';

const _file = (name: 'x.zip', url: 'x', bytes: 100, sha256: 'x');

class _Installer extends UpdateInstaller {
  _Installer() : super('unused');

  String? result;
  Object? problem;
  Completer<void>? hold;
  int downloads = 0;
  bool installed = true;

  @override
  Future<String?> takeResult() async => result;

  @override
  Future<void> clear() async {}

  @override
  Future<String> download(
    ReleaseFile file, {
    void Function(double progress)? progress,
    CancelToken? cancel,
  }) async {
    downloads++;
    progress?.call(0.5);
    await hold?.future;
    if (cancel?.cancelled ?? false) throw const UpdateCancelled();
    if (problem case final problem?) throw problem;
    return 'x.zip';
  }

  @override
  Future<bool> install(ReleaseFile file) async {
    if (problem case final problem?) throw problem;
    return installed;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late DateTime now;
  late int asked;
  late int quits;
  late _Installer installer;
  Release? online;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    now = DateTime(2026, 12, 25, 9);
    asked = 0;
    quits = 0;
    installer = _Installer();
    online = (version: '99.0.0', notes: 'New', file: null);
  });
  tearDown(() => db.close());

  /// Opens the app: a new container on the same database.
  Future<(UpdateNotifier, UpdateState Function())> open() async {
    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        updateClockProvider.overrideWithValue(() => now),
        updateInstallerProvider.overrideWith((ref) => installer),
        quitForUpdateProvider.overrideWithValue(() async => quits++),
        latestReleaseProvider.overrideWithValue(() async {
          asked++;
          return online ?? (throw const SocketException('offline'));
        }),
      ],
    );
    addTearDown(container.dispose);
    container.listen(updateProvider, (_, _) {});
    final notifier = container.read(updateProvider.notifier);
    await pumpEventQueue();
    return (notifier, () => container.read(updateProvider));
  }

  test('looks once a day, and remembers what it found', () async {
    var (_, state) = await open();
    expect(asked, 1);
    expect(state().popupDue, isTrue);

    now = now.add(const Duration(hours: 5));
    (_, state) = await open();
    expect(asked, 1);
    expect(state().newer?.version, '99.0.0');
    expect(state().popupDue, isTrue);

    now = now.add(const Duration(hours: 20));
    await open();
    expect(asked, 2);
  });

  test('Later hides that version for three days, not the next one', () async {
    var (notifier, state) = await open();
    await notifier.later();
    expect(state().popupDue, isFalse);

    now = now.add(const Duration(days: 2));
    (notifier, state) = await open();
    expect(state().popupDue, isFalse);

    online = (version: '99.0.1', notes: '', file: null);
    now = now.add(const Duration(hours: 25));
    (notifier, state) = await open();
    expect(state().newer?.version, '99.0.1');
    expect(state().popupDue, isTrue);
    await notifier.later();

    now = now.add(const Duration(days: 3, minutes: 1));
    await notifier.checkIfDue();
    expect(state().popupDue, isTrue);
  });

  test('offline it stays quiet, and tries again after a while', () async {
    online = null;
    final (notifier, state) = await open();
    expect(state().problem, isNull);
    expect(state().checking, isFalse);
    await notifier.checkIfDue();
    expect(asked, 1);
    await notifier.checkNow();
    expect(asked, 2);
    expect(state().problem, contains('No internet connection'));

    now = now.add(const Duration(hours: 2));
    online = (version: '99.0.0', notes: '', file: null);
    await notifier.checkIfDue();
    expect(state().popupDue, isTrue);
    expect(state().problem, isNull);
  });

  test('an older or the same version is no news', () async {
    online = (version: '1.0.0', notes: '', file: null);
    final (_, state) = await open();
    expect(state().newer, isNull);
    expect(state().checkedAt, now);
  });

  test('without pop-ups each version gets one short message', () async {
    online = (version: '1.0.0', notes: '', file: null);
    var (notifier, state) = await open();
    await notifier.setPopup(false);

    online = (version: '99.0.0', notes: '', file: null);
    now = now.add(const Duration(days: 1));
    (notifier, state) = await open();
    expect(state().popupDue, isFalse);
    expect(state().messageDue, isTrue);
    await notifier.told();
    expect(state().messageDue, isFalse);

    now = now.add(const Duration(days: 9));
    (notifier, state) = await open();
    expect(state().newer, isNotNull);
    expect(state().messageDue, isFalse);

    online = (version: '99.0.1', notes: '', file: null);
    now = now.add(const Duration(days: 1));
    (_, state) = await open();
    expect(state().messageDue, isTrue);
  });

  test('moving the switch does not tell of a version already seen', () async {
    final (notifier, state) = await open();
    await notifier.setPopup(false);
    expect(state().messageDue, isFalse);
    await notifier.setPopup(true);
    expect(state().popupDue, isFalse);
    expect(state().newer, isNotNull);
  });

  test('downloads, then installs and quits', () async {
    online = (version: '99.0.0', notes: '', file: _file);
    installer.hold = Completer();
    final (notifier, state) = await open();
    final download = notifier.download();
    await pumpEventQueue();
    expect(state().step, UpdateStep.downloading);
    expect(state().progress, 0.5);
    // Not in the way while it runs, nor twice.
    expect(state().popupDue, isFalse);
    await notifier.download();
    expect(installer.downloads, 1);

    installer.hold!.complete();
    await download;
    expect(state().step, UpdateStep.ready);
    await notifier.install();
    expect(quits, 1);
    // Opened again by a failed install, it says so before asking again.
    installer.result = 'broken';
    final (_, after) = await open();
    expect(after().notice, isNotNull);
    expect(after().popupDue, isFalse);
  }, skip: !Platform.isWindows);

  test('a stopped download can be started again', () async {
    online = (version: '99.0.0', notes: '', file: _file);
    final hold = installer.hold = Completer();
    final (notifier, state) = await open();
    unawaited(notifier.download());
    await pumpEventQueue();
    notifier.cancel();
    expect(state().step, UpdateStep.none);
    expect(state().trouble, isNull);

    installer.hold = null;
    final again = notifier.download();
    await pumpEventQueue();
    expect(installer.downloads, 1);
    hold.complete();
    await again;
    expect(installer.downloads, 2);
    expect(state().step, UpdateStep.ready);
  });

  test('says why a download or an install failed', () async {
    online = (version: '99.0.0', notes: '', file: _file);
    final (notifier, state) = await open();
    installer.problem = const SocketException('x');
    await notifier.download();
    expect(state().step, UpdateStep.none);
    expect(state().trouble, contains('No internet connection'));

    installer.problem = null;
    await notifier.download();
    expect(state().trouble, isNull);
    installer.problem = const UpdateException('No room.');
    await notifier.install();
    expect(state().step, UpdateStep.none);
    expect(state().trouble, contains('No room.'));
    expect(quits, 0);
  });

  test('tells once how the last install went', () async {
    installer.result = '';
    var (notifier, state) = await open();
    expect(state().notice, contains('is now version'));
    notifier.noticeShown();
    expect(state().notice, isNull);

    installer.result = 'broken';
    (_, state) = await open();
    expect(state().notice, contains("didn't work"));
  });

  test('a clock set back does not stop it', () async {
    await open();
    now = now.subtract(const Duration(days: 400));
    await open();
    expect(asked, 2);
  });
}

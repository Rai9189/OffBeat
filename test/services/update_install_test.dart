import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/services/update_install.dart';
import 'package:offbeat/services/updater.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory temp;
  setUp(() async => temp = await Directory.systemTemp.createTemp('ob-update'));
  tearDown(() async {
    // The update script may still be closing on a busy computer.
    for (var i = 0; ; i++) {
      try {
        await temp.delete(recursive: true);
        return;
      } on FileSystemException {
        if (i == 50) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
    }
  });

  group('download', () {
    final bytes = Uint8List.fromList(List.generate(300000, (i) => i * 7 % 251));
    late HttpServer server;
    late int asked;
    late Future<void> Function(HttpResponse response) answer;

    setUp(() async {
      asked = 0;
      answer = (response) async => response.add(bytes);
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        asked++;
        try {
          await answer(request.response);
          await request.response.close();
        } catch (_) {
          // The app hung up.
        }
      });
    });
    tearDown(() => server.close(force: true));

    ReleaseFile file({String? sum, int? size}) => (
      name: 'OffBeat-9.zip',
      url: 'http://127.0.0.1:${server.port}/x',
      bytes: size ?? bytes.length,
      sha256: sum ?? sha256.convert(bytes).toString(),
    );
    UpdateInstaller installer() => UpdateInstaller(
      p.join(temp.path, 'updates'),
      idle: const Duration(seconds: 1),
    );
    List<String> kept() {
      final dir = Directory(p.join(temp.path, 'updates'));
      return dir.existsSync()
          ? [for (final f in dir.listSync()) p.basename(f.path)]
          : [];
    }

    test('a whole file is kept, and not downloaded twice', () async {
      final steps = <double>[];
      final path = await installer().download(file(), progress: steps.add);
      expect(await File(path).readAsBytes(), bytes);
      expect(steps.last, 1);
      expect(await installer().download(file()), path);
      expect(asked, 1);
    });

    test('a changed file is refused', () async {
      await expectLater(
        installer().download(file(sum: '0' * 64)),
        throwsA(isA<UpdateException>()),
      );
      expect(kept(), isEmpty);
    });

    test('a damaged one from before is fetched again', () async {
      final path = await installer().download(file());
      await File(path).writeAsString('half');
      await installer().download(file());
      expect(await File(path).readAsBytes(), bytes);
      expect(asked, 2);
    });

    test('too much, too little, an error or silence: nothing kept', () async {
      for (final bad in <Future<void> Function(HttpResponse)>[
        (r) async => r.add([...bytes, 1]),
        (r) async => r.add(bytes.sublist(1)),
        (r) async => r.statusCode = 404,
        (r) async {
          r
            ..contentLength = bytes.length
            ..add(bytes.sublist(0, 1000));
          await r.flush();
          await Future<void>.delayed(const Duration(seconds: 3));
        },
      ]) {
        answer = bad;
        await expectLater(installer().download(file()), throwsException);
        expect(kept(), isEmpty);
      }
    });

    test('stopping ends it and leaves nothing', () async {
      final cancel = CancelToken();
      answer = (r) async {
        for (var i = 0; i < 100; i++) {
          r.add(bytes.sublist(0, 1000));
          await r.flush();
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
      };
      await expectLater(
        installer().download(
          file(),
          cancel: cancel,
          progress: (_) => cancel.cancelled = true,
        ),
        throwsA(isA<UpdateCancelled>()),
      );
      expect(kept(), isEmpty);
    });
  });

  // The real script, on folders with awkward names and small programs of
  // Windows in OffBeat.exe's place: whoami ends well, where with an error.
  group('the script on Windows', () {
    late Directory app;
    late Directory work;

    File inApp(String name) => File(p.join(app.path, name));

    Future<void> program(String folder, String name) =>
        File(p.join(Platform.environment['SystemRoot']!, 'System32', name))
            .copy(p.join(folder, 'OffBeat.exe'));

    setUp(() async {
      app = await Directory(p.join(temp.path, "Rai's [app] é")).create();
      work = await Directory(p.join(temp.path, 'work & more')).create();
      await program(app.path, 'whoami.exe');
      await inApp('lib.dll').writeAsString('old');
      await inApp('my notes.txt').writeAsString('mine');
      await Directory(p.join(app.path, 'data')).create();
      await inApp(p.join('data', 'app.so')).writeAsString('old');
    });

    Future<void> run(String newProgram, {int appPid = 0x7ffffff0}) async {
      final fresh = p.join(work.path, 'new');
      await Directory(p.join(fresh, 'data', 'more')).create(recursive: true);
      await program(fresh, newProgram);
      for (final name in ['lib.dll', r'data\app.so', r'data\more\[x].txt']) {
        await File(p.join(fresh, name)).writeAsString('new');
      }
      final script = File(p.join(work.path, 'update.ps1'));
      await script.writeAsString(updateScript);
      final result = await Process.run('powershell.exe', [
        '-NoProfile',
        '-NonInteractive',
        '-ExecutionPolicy',
        'Bypass',
        '-File',
        script.path,
        '-AppId',
        '$appPid',
        '-From',
        fresh,
        '-To',
        app.path,
        '-Work',
        work.path,
      ]);
      expect(result.exitCode, 0, reason: '${result.stderr}');
    }

    test('swaps the files and leaves other ones alone', () async {
      await run('whoami.exe');
      expect(await inApp('lib.dll').readAsString(), 'new');
      expect(await inApp(r'data\app.so').readAsString(), 'new');
      expect(await inApp(r'data\more\[x].txt').readAsString(), 'new');
      expect(await inApp('my notes.txt').readAsString(), 'mine');
      expect(await UpdateInstaller(work.path).takeResult(), '');
      expect(await UpdateInstaller(work.path).takeResult(), isNull);
      expect(Directory(p.join(work.path, 'old')).existsSync(), isFalse);
      expect(Directory(p.join(work.path, 'new')).existsSync(), isFalse);
    });

    test('a new version that crashes makes way for the old one', () async {
      final before = await inApp('OffBeat.exe').readAsBytes();
      await run('where.exe');
      expect(await inApp('OffBeat.exe').readAsBytes(), before);
      expect(await inApp('lib.dll').readAsString(), 'old');
      expect(await inApp(r'data\app.so').readAsString(), 'old');
      expect(inApp(r'data\more\[x].txt').existsSync(), isFalse);
      expect(
        await UpdateInstaller(work.path).takeResult(),
        contains('stopped with code'),
      );
    });

    test('a file that stays locked puts everything back', () async {
      // Read by another program that lets nobody move it.
      final lock = await Process.start(
        'powershell.exe',
        [
          '-NoProfile',
          '-Command',
          r"$f=[IO.File]::Open($env:OB_LOCK,'Open','Read','None');"
              "'locked'; Start-Sleep 60",
        ],
        environment: {'OB_LOCK': inApp('lib.dll').path},
      );
      addTearDown(lock.kill);
      await lock.stdout.first;
      final before = await inApp('OffBeat.exe').readAsBytes();
      await run('where.exe');
      lock.kill();
      await lock.exitCode;
      expect(await inApp('OffBeat.exe').readAsBytes(), before);
      expect(await inApp('lib.dll').readAsString(), 'old');
      expect(await inApp(r'data\app.so').readAsString(), 'old');
      expect(await UpdateInstaller(work.path).takeResult(), isNotEmpty);
    }, timeout: const Timeout(Duration(minutes: 1)));

    test('waits until OffBeat has closed', () async {
      final running = await Process.start('powershell.exe', [
        '-NoProfile',
        '-Command',
        'Start-Sleep 60',
      ]);
      final done = run('whoami.exe', appPid: running.pid);
      await Future<void>.delayed(const Duration(seconds: 3));
      expect(await inApp('lib.dll').readAsString(), 'old');
      running.kill();
      await done;
      expect(await inApp('lib.dll').readAsString(), 'new');
    });

    test('from the zip to the new version, once the app is closed', () async {
      final fresh = await Directory(p.join(temp.path, 'zip')).create();
      await Directory(p.join(fresh.path, 'data')).create();
      await program(fresh.path, 'whoami.exe');
      for (final name in ['lib.dll', 'flutter_windows.dll', r'data\app.so']) {
        await File(p.join(fresh.path, name)).writeAsString('new');
      }
      final zip = p.join(temp.path, 'new.zip');
      final made = await Process.run(
        p.join(Platform.environment['SystemRoot']!, 'System32', 'tar.exe'),
        ['-a', '-cf', zip, '-C', fresh.path, '.'],
      );
      expect(made.exitCode, 0, reason: '${made.stderr}');

      final running = await Process.start('powershell.exe', [
        '-NoProfile',
        '-Command',
        'Start-Sleep 60',
      ]);
      final installer = UpdateInstaller(work.path);
      await installer.prepareWindows(zip, app.path, running.pid);
      expect(await inApp('lib.dll').readAsString(), 'old');
      running.kill();
      String? result;
      for (var i = 0; i < 100 && result == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
        result = await installer.takeResult();
      }
      expect(result, '');
      expect(await inApp('lib.dll').readAsString(), 'new');
      expect(await inApp('my notes.txt').readAsString(), 'mine');
      // The script tidies up last.
      for (
        var i = 0;
        i < 50 && Directory(p.join(work.path, 'new')).existsSync();
        i++
      ) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    });

    test('a zip that is no OffBeat changes nothing', () async {
      final zip = File(p.join(work.path, 'x.zip'));
      await zip.writeAsString('no zip');
      await expectLater(
        UpdateInstaller(work.path).prepareWindows(zip.path, app.path, 1),
        throwsA(isA<UpdateException>()),
      );
      expect(await inApp('lib.dll').readAsString(), 'old');
    });
  }, skip: !Platform.isWindows);
}

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/services/sync.dart';
import 'package:path/path.dart' as p;

void main() {
  late SyncHost host;
  late List<String> received;
  late List<String> arrived;
  late List<(String, String)> renamed;
  late Directory laptop;
  late Directory phone;

  setUp(() async {
    received = [];
    arrived = [];
    renamed = [];
    laptop = Directory.systemTemp.createTempSync('offbeat_laptop');
    phone = Directory.systemTemp.createTempSync('offbeat_phone');
    final song = File('${laptop.path}/Big In Japan.mp3')
      ..writeAsBytesSync(List.generate(300000, (i) => i % 251));
    host = await SyncHost.start(
      name: 'Laptop',
      code: '0482',
      // A port of its own, so a running OffBeat doesn't get in the way.
      port: 47299,
      export: () async => 'laptop data',
      receive: (data) async => received.add(data),
      library: () async => [
        (path: song.path, title: 'Big In Japan', artist: 'Bintang'),
      ],
      inbox: '${laptop.path}/OffBeat',
      received: arrived.add,
      replaced: (from, to) => renamed.add((from, to)),
    );
  });

  tearDown(() async {
    await host.stop();
    // Windows may still hold a just-closed file for a moment.
    await Future<void>.delayed(const Duration(milliseconds: 200));
    for (final dir in [laptop, phone]) {
      try {
        dir.deleteSync(recursive: true);
      } on FileSystemException {
        // Left in the temp folder; harmless.
      }
    }
  });

  SyncPeer peer() =>
      (name: 'Laptop', address: InternetAddress.loopbackIPv4, port: host.port);

  test('the right code swaps data both ways', () async {
    final reply = await syncWith(peer(), '0482', 'phone data');
    expect(reply.data, 'laptop data');
    expect(reply.library.single.file, 'Big In Japan.mp3');
    expect(reply.library.single.size, 300000);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(received, ['phone data']);
  });

  test('songs copy both ways, whole, and never over a file', () async {
    final offered = (await syncWith(peer(), '0482', '')).library.single;

    final saved = await fetchSong(peer(), '0482', offered, phone.path);
    expect(
      File(saved).readAsBytesSync(),
      File('${laptop.path}/Big In Japan.mp3').readAsBytesSync(),
    );
    // Copying it again doesn't overwrite what's there.
    await expectLater(
      fetchSong(peer(), '0482', offered, phone.path),
      throwsA(isA<SyncException>()),
    );

    final mine = File('${phone.path}/Sign.m4a')
      ..writeAsBytesSync(List.generate(70000, (i) => i % 7));
    await sendSong(peer(), '0482', mine.path);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final there = File('${laptop.path}/OffBeat/Sign.m4a');
    expect(there.readAsBytesSync(), mine.readAsBytesSync());
    expect(arrived.map(p.normalize), [p.normalize(there.path)]);
    // No half-written leftovers.
    expect(
      Directory('${laptop.path}/OffBeat')
          .listSync()
          .map((e) => p.basename(e.path)),
      ['Sign.m4a'],
    );
  });

  test('the copy kept replaces the other, file name too', () async {
    final offered = (await syncWith(peer(), '0482', '')).library.single;
    expect(
      offered.modified.difference(DateTime.now()).abs(),
      lessThan(const Duration(minutes: 1)),
    );

    // The laptop's copy goes over the phone's, and takes its name.
    final old = File('${phone.path}/big in japan (1).mp3')
      ..writeAsBytesSync([1, 2, 3]);
    final saved = await fetchSong(
      peer(),
      '0482',
      offered,
      phone.path,
      replacing: old.path,
    );
    expect(p.basename(saved), 'Big In Japan.mp3');
    expect(File(saved).lengthSync(), 300000);
    expect(old.existsSync(), isFalse);

    // The phone's edited copy goes over the laptop's, under the phone's
    // name.
    final edited = File('${phone.path}/Big In Japan (Live).mp3')
      ..writeAsBytesSync(List.generate(1000, (i) => i % 3));
    await sendSong(peer(), '0482', edited.path, replaces: offered);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final there = File('${laptop.path}/Big In Japan (Live).mp3');
    expect(there.readAsBytesSync(), edited.readAsBytesSync());
    expect(File('${laptop.path}/Big In Japan.mp3').existsSync(), isFalse);
    expect(arrived, isEmpty);
    expect(
      [for (final (from, to) in renamed) (p.basename(from), p.basename(to))],
      [('Big In Japan.mp3', 'Big In Japan (Live).mp3')],
    );
  });

  test('a copy kept under the same name just replaces it', () async {
    final offered = (await syncWith(peer(), '0482', '')).library.single;
    final edited = File('${phone.path}/Big In Japan.mp3')
      ..writeAsBytesSync(List.generate(1000, (i) => i % 3));
    await sendSong(peer(), '0482', edited.path, replaces: offered);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final there = File('${laptop.path}/Big In Japan.mp3');
    expect(there.readAsBytesSync(), edited.readAsBytesSync());
    expect(arrived.map(p.normalize), [p.normalize(there.path)]);
    expect(renamed, isEmpty);
  });

  test('a wrong code is refused and nothing is taken', () async {
    await expectLater(
      syncWith(peer(), '1111', 'phone data'),
      throwsA(isA<SyncException>()),
    );
    expect(received, isEmpty);
  });

  test('too many wrong codes stop the host', () async {
    for (var i = 0; i < SyncHost.maxWrongCodes; i++) {
      await expectLater(
        syncWith(peer(), '1111', ''),
        throwsA(isA<SyncException>()),
      );
    }
    await host.stoppedByItself.timeout(const Duration(seconds: 2));
    await expectLater(
      syncWith(peer(), '0482', ''),
      throwsA(isA<SyncException>()),
    );
  });

  test(
    'a connection already open loses its turn when the host stops',
    () async {
      // Opened before the guessing, holding on to try the code afterwards.
      final early = await Socket.connect(
        InternetAddress.loopbackIPv4,
        host.port,
      );
      final replies = <int>[];
      final closed = early.listen(replies.addAll).asFuture<void>();
      for (var i = 0; i < SyncHost.maxWrongCodes; i++) {
        await expectLater(
          syncWith(peer(), '1111', ''),
          throwsA(isA<SyncException>()),
        );
      }
      await host.stoppedByItself.timeout(const Duration(seconds: 2));
      early.write('{"code":"0482","data":""}\n');
      await closed
          .timeout(const Duration(seconds: 2))
          .catchError((Object _) {});
      expect(String.fromCharCodes(replies), isNot(contains('laptop data')));
      expect(received, isEmpty);
      early.destroy();
    },
  );

  test('only a few connections wait for a code at once', () async {
    final idle = [
      for (var i = 0; i < SyncHost.maxWaiting; i++)
        await Socket.connect(InternetAddress.loopbackIPv4, host.port),
    ];
    await Future<void>.delayed(const Duration(milliseconds: 100));
    // One more is turned away until one of them goes.
    await expectLater(
      syncWith(peer(), '0482', ''),
      throwsA(isA<SyncException>()),
    );
    idle.first.destroy();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect((await syncWith(peer(), '0482', '')).data, 'laptop data');
    for (final socket in idle) {
      socket.destroy();
    }
  });

  test('only songs are taken, under plain names', () async {
    expect(isSyncableName('Sign.m4a'), isTrue);
    for (final name in [
      '..',
      '.',
      '',
      '.hidden.mp3',
      'notes.url',
      'shortcut.lnk',
      'desktop.ini',
      r'..\Sign.mp3',
      'a/b.mp3',
    ]) {
      expect(isSyncableName(name), isFalse, reason: name);
    }

    final link = File('${phone.path}/notes.url')..writeAsStringSync('x');
    await expectLater(
      sendSong(peer(), '0482', link.path),
      throwsA(isA<SyncException>()),
    );
    expect(Directory('${laptop.path}/OffBeat').existsSync(), isFalse);
  });

  test('a strange new name keeps the song where it was', () async {
    final offered = (await syncWith(peer(), '0482', '')).library.single;
    final old = File('${phone.path}/Big In Japan.mp3')
      ..writeAsBytesSync([1, 2, 3]);
    // As if a host had sent ".." as the song's name.
    final saved = await fetchSong(
      peer(),
      '0482',
      (
        index: offered.index,
        file: '..',
        title: offered.title,
        artist: offered.artist,
        size: offered.size,
        modified: offered.modified,
        audio: offered.audio,
      ),
      phone.path,
      replacing: old.path,
    );
    expect(p.normalize(saved), p.normalize(old.path));
    expect(old.lengthSync(), 300000);
  });

  test(
    'connecting tries again while the other side isn\'t there yet',
    () async {
      // A free port, with nothing on it for now.
      final probe = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final port = probe.port;
      await probe.close();

      await expectLater(
        connectWithRetry(
          InternetAddress.loopbackIPv4,
          port,
          tries: 2,
          pause: const Duration(milliseconds: 50),
        ),
        throwsA(isA<SocketException>()),
      );

      final late = Future.delayed(
        const Duration(milliseconds: 150),
        () => ServerSocket.bind(InternetAddress.loopbackIPv4, port),
      );
      final socket = await connectWithRetry(
        InternetAddress.loopbackIPv4,
        port,
        pause: const Duration(milliseconds: 300),
      );
      socket.destroy();
      await (await late).close();
    },
  );

  test('the phone finds the laptop on this computer', () async {
    final found = await findSyncHosts(port: 47299).first
        .timeout(const Duration(seconds: 5));
    expect((found.name, found.port), ('Laptop', host.port));
  });
}

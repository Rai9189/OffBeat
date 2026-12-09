import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/services/sync.dart';
import 'package:path/path.dart' as p;

void main() {
  late SyncHost host;
  late List<String> received;
  late List<String> arrived;
  late Directory laptop;
  late Directory phone;

  setUp(() async {
    received = [];
    arrived = [];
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

  test('a newer copy replaces the same song, either way', () async {
    final offered = (await syncWith(peer(), '0482', '')).library.single;
    expect(
      offered.modified.difference(DateTime.now()).abs(),
      lessThan(const Duration(minutes: 1)),
    );

    // The laptop's copy goes over the phone's older one.
    final old = File('${phone.path}/Big In Japan.mp3')
      ..writeAsBytesSync([1, 2, 3]);
    await fetchSong(
      peer(),
      '0482',
      offered,
      phone.path,
      replacing: old.path,
    );
    expect(old.lengthSync(), 300000);

    // The phone's edited copy goes over the laptop's.
    final edited = File('${phone.path}/edited.mp3')
      ..writeAsBytesSync(List.generate(1000, (i) => i % 3));
    await sendSong(peer(), '0482', edited.path, replaces: offered);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final there = File('${laptop.path}/Big In Japan.mp3');
    expect(there.readAsBytesSync(), edited.readAsBytesSync());
    expect(arrived.map(p.normalize), [p.normalize(there.path)]);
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

  test('the phone finds the laptop on this computer', () async {
    final found = await findSyncHosts(port: 47299).first
        .timeout(const Duration(seconds: 5));
    expect((found.name, found.port), ('Laptop', host.port));
  });
}

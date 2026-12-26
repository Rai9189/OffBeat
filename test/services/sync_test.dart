import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/services/sync.dart';
import 'package:offbeat/services/sync_pairing.dart';
import 'package:path/path.dart' as p;

void main() {
  late SyncHost host;
  late List<String> received;
  late List<String> arrived;
  late List<(String, String)> renamed;
  late Directory laptop;
  late Directory phone;
  late Directory identities;
  late SyncIdentity identity;
  late SyncIdentity stranger;
  late List<Paired> phones;
  late void Function(PairRequest)? asked;
  late Future<SongParts> Function(
    PartsRequest,
    void Function(double),
    Future<void>,
  )
  parts;

  setUpAll(() async {
    identities = Directory.systemTemp.createTempSync('offbeat_identity');
    [identity, stranger] = await Future.wait([
      for (final name in ['laptop', 'stranger'])
        SyncIdentity.loadOrMake(File('${identities.path}/$name.json')),
    ]);
  });

  tearDownAll(() => identities.deleteSync(recursive: true));

  final secret = 'a' * 64;
  SyncLogin login() => (phone: 'phone', secret: secret, laptop: identity.id);
  SyncLogin wrong() => (phone: 'phone', secret: 'b' * 64, laptop: identity.id);

  setUp(() async {
    received = [];
    arrived = [];
    renamed = [];
    asked = null;
    parts = (_, _, _) async => throw const SyncException('No parts');
    phones = [
      Paired(
        id: 'phone',
        name: 'A34',
        secret: hashOf(secret),
        since: DateTime.now(),
      ),
    ];
    laptop = Directory.systemTemp.createTempSync('offbeat_laptop');
    phone = Directory.systemTemp.createTempSync('offbeat_phone');
    final song = File('${laptop.path}/Big In Japan.mp3')
      ..writeAsBytesSync(List.generate(300000, (i) => i % 251));
    host = await SyncHost.start(
      name: 'Laptop',
      identity: identity,
      phones: () => phones,
      pairing: () => asked,
      paired: (phone) async => phones = [...phones, phone],
      parts: (song, progress, gone) => parts(song, progress, gone),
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

  SyncPeer peer() => (
    name: 'Laptop',
    address: InternetAddress.loopbackIPv4,
    port: host.port,
    id: identity.id,
  );

  test('a paired phone swaps data both ways', () async {
    final reply = await syncWith(peer(), login(), 'phone data');
    expect(reply.data, 'laptop data');
    expect(reply.library.single.file, 'Big In Japan.mp3');
    expect(reply.library.single.size, 300000);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(received, ['phone data']);
  });

  test('songs copy both ways, whole, and never over a file', () async {
    final offered = (await syncWith(peer(), login(), '')).library.single;

    final saved = await fetchSong(peer(), login(), offered, phone.path);
    expect(
      File(saved).readAsBytesSync(),
      File('${laptop.path}/Big In Japan.mp3').readAsBytesSync(),
    );
    // Copying it again doesn't overwrite what's there.
    await expectLater(
      fetchSong(peer(), login(), offered, phone.path),
      throwsA(isA<SyncException>()),
    );

    final mine = File('${phone.path}/Sign.m4a')
      ..writeAsBytesSync(List.generate(70000, (i) => i % 7));
    await sendSong(peer(), login(), mine.path);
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
    final offered = (await syncWith(peer(), login(), '')).library.single;
    expect(
      offered.modified.difference(DateTime.now()).abs(),
      lessThan(const Duration(minutes: 1)),
    );

    // The laptop's copy goes over the phone's, and takes its name.
    final old = File('${phone.path}/big in japan (1).mp3')
      ..writeAsBytesSync([1, 2, 3]);
    final saved = await fetchSong(
      peer(),
      login(),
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
    await sendSong(peer(), login(), edited.path, replaces: offered);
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
    final offered = (await syncWith(peer(), login(), '')).library.single;
    final edited = File('${phone.path}/Big In Japan.mp3')
      ..writeAsBytesSync(List.generate(1000, (i) => i % 3));
    await sendSong(peer(), login(), edited.path, replaces: offered);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final there = File('${laptop.path}/Big In Japan.mp3');
    expect(there.readAsBytesSync(), edited.readAsBytesSync());
    expect(arrived.map(p.normalize), [p.normalize(there.path)]);
    expect(renamed, isEmpty);
  });

  test('a wrong secret is refused and nothing is taken', () async {
    await expectLater(
      syncWith(peer(), wrong(), 'phone data'),
      throwsA(isA<SyncException>()),
    );
    expect(received, isEmpty);
  });

  test('a forgotten phone is told so', () async {
    phones = [];
    await expectLater(
      syncWith(peer(), login(), 'phone data'),
      throwsA(isA<SyncForgottenException>()),
    );
    expect(received, isEmpty);
  });

  test('a laptop with another certificate gets nothing', () async {
    final seen = <int>[];
    final fake = await SecureServerSocket.bind(
      InternetAddress.loopbackIPv4,
      0,
      stranger.context,
    );
    fake.listen((s) => s.listen(seen.addAll, onError: (_) {}), onError: (_) {});
    await expectLater(
      syncWith(
        (
          name: 'Laptop',
          address: InternetAddress.loopbackIPv4,
          port: fake.port,
          id: identity.id,
        ),
        login(),
        'phone data',
      ),
      throwsA(
        isA<SyncException>().having(
          (e) => e.message,
          'message',
          contains("isn't the laptop"),
        ),
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(seen, isEmpty);
    await fake.close();
  });

  test('nothing readable goes over the network', () async {
    final seen = <int>[];
    final tap = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    tap.listen((from) async {
      final to = await Socket.connect(InternetAddress.loopbackIPv4, host.port);
      from.listen(
        (d) {
          seen.addAll(d);
          to.add(d);
        },
        onDone: to.destroy,
        onError: (_) {},
      );
      to.listen(
        (d) {
          seen.addAll(d);
          from.add(d);
        },
        onDone: from.destroy,
        onError: (_) {},
      );
    });
    final reply = await syncWith(
      (
        name: 'Laptop',
        address: InternetAddress.loopbackIPv4,
        port: tap.port,
        id: identity.id,
      ),
      login(),
      'phone data',
    );
    expect(reply.data, 'laptop data');
    final text = String.fromCharCodes(seen);
    expect(text.length, greaterThan(500));
    for (final word in ['phone data', 'laptop data', 'Big In Japan', secret]) {
      expect(text, isNot(contains(word)));
    }
    await tap.close();
  });

  group('pairing', () {
    Future<Paired?> pair(
      Future<bool> Function(String number, Future<void> gone) confirm,
    ) => pairWith(peer(), phone: 'new', name: 'S99', confirm: confirm);

    test('both screens show one number, and then they sync', () async {
      String? there;
      asked = (request) {
        expect(request.name, 'S99');
        there = request.number;
        request.answer(true);
      };
      String? here;
      final laptop = await pair((number, _) async {
        here = number;
        return true;
      });
      expect(here, matches(r'^\d{6}$'));
      expect(there, here);
      expect(laptop!.id, identity.id);
      expect(phones.last.id, 'new');
      expect(phones.last.secret, isNot(laptop.secret));
      final reply = await syncWith(peer(), (
        phone: 'new',
        secret: laptop.secret,
        laptop: laptop.id,
      ), 'x');
      expect(reply.data, 'laptop data');
    });

    test('no on either side pairs nothing', () async {
      final before = phones.length;
      final gone = Completer<void>();
      asked = (request) => request.gone.then((_) => gone.complete());
      expect(await pair((_, _) async => false), isNull);
      await gone.future.timeout(const Duration(seconds: 2));

      asked = (request) => request.answer(false);
      await expectLater(
        pair((_, gone) async {
          await gone.timeout(const Duration(seconds: 2));
          return false;
        }),
        throwsA(isA<SyncException>()),
      );
      expect(phones, hasLength(before));
    });

    test('only while the laptop is ready to pair', () async {
      await expectLater(
        pair((_, _) async => true),
        throwsA(
          isA<SyncException>().having(
            (e) => e.message,
            'message',
            contains('Sync with phone'),
          ),
        ),
      );
    });

    test('something in between makes the numbers differ', () async {
      // It pairs with the laptop as the phone, and with the phone as the
      // laptop, passing everything on: only its certificate is its own.
      final between = await SecureServerSocket.bind(
        InternetAddress.loopbackIPv4,
        0,
        stranger.context,
      );
      between.listen((from) async {
        final to = await SecureSocket.connect(
          InternetAddress.loopbackIPv4,
          host.port,
          onBadCertificate: (_) => true,
        );
        from.listen(to.add, onDone: to.destroy, onError: (_) {});
        to.listen(from.add, onDone: from.destroy, onError: (_) {});
      });
      final there = Completer<String>();
      asked = (request) => there.complete(request.number);
      String? here;
      await pairWith(
        (
          name: 'Laptop',
          address: InternetAddress.loopbackIPv4,
          port: between.port,
          id: stranger.id,
        ),
        phone: 'new',
        name: 'S99',
        confirm: (number, _) async {
          here = number;
          return false;
        },
      );
      expect(here, isNot(await there.future));
      await between.close();
    });
  });

  group('parts for karaoke', () {
    final request = (audio: 'x', file: 'a.mp3', title: 'A', artist: 'B');
    late String music = '${phone.path}/music.m4a.new';
    late String singer = '${phone.path}/singer.m4a.new';
    setUp(() {
      music = '${phone.path}/music.m4a.new';
      singer = '${phone.path}/singer.m4a.new';
    });

    test('both arrive whole, with news while they are made', () async {
      final a = File('${laptop.path}/m')
        ..writeAsBytesSync(List.generate(200000, (i) => i % 250));
      final b = File('${laptop.path}/s')
        ..writeAsBytesSync(List.generate(90001, (i) => i % 7));
      final bytes = (a.readAsBytesSync(), b.readAsBytesSync());
      parts = (song, progress, _) async {
        expect(song, request);
        progress(0.5);
        await Future<void>.delayed(const Duration(milliseconds: 1500));
        return (music: a.path, singer: b.path);
      };
      final news = <(double, double)>[];
      await fetchParts(
        peer(),
        login(),
        request,
        music: music,
        singer: singer,
        progress: (making, copying) => news.add((making, copying)),
      );
      expect(File(music).readAsBytesSync(), bytes.$1);
      expect(File(singer).readAsBytesSync(), bytes.$2);
      expect(news.first, (0.5, 0));
      expect(news.last, (1, 1));
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(a.existsSync() || b.existsSync(), isFalse);
    });

    test('the laptop hears when the phone no longer wants it', () async {
      final stopped = Completer<void>();
      parts = (_, _, gone) async {
        await gone;
        stopped.complete();
        throw StateError('gone');
      };
      final cancel = Completer<void>();
      Timer(const Duration(milliseconds: 300), cancel.complete);
      await expectLater(
        fetchParts(
          peer(),
          login(),
          request,
          music: music,
          singer: singer,
          cancelled: cancel.future,
        ),
        throwsA(isA<SyncException>()),
      );
      await stopped.future.timeout(const Duration(seconds: 3));
      expect(File(music).existsSync(), isFalse);
    });

    test('a laptop that closes half-way is named', () async {
      parts = (_, progress, _) {
        progress(0.2);
        Timer(const Duration(milliseconds: 300), host.stop);
        return Completer<SongParts>().future;
      };
      await expectLater(
        fetchParts(peer(), login(), request, music: music, singer: singer),
        throwsA(
          isA<SyncException>().having(
            (e) => e.message,
            'message',
            contains('Is OffBeat still open there?'),
          ),
        ),
      );
    });

    test('why not is told in words', () async {
      await expectLater(
        fetchParts(peer(), login(), request, music: music, singer: singer),
        throwsA(
          isA<SyncException>().having((e) => e.message, 'message', 'No parts'),
        ),
      );
    });
  });

  test('only a few strangers are listened to at once', () async {
    final idle = [
      for (var i = 0; i < SyncHost.maxWaiting; i++)
        await Socket.connect(InternetAddress.loopbackIPv4, host.port),
    ];
    await Future<void>.delayed(const Duration(milliseconds: 100));
    // One more is turned away until one of them goes.
    await expectLater(
      syncWith(peer(), login(), ''),
      throwsA(isA<SyncException>()),
    );
    idle.first.destroy();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect((await syncWith(peer(), login(), '')).data, 'laptop data');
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
      sendSong(peer(), login(), link.path),
      throwsA(isA<SyncException>()),
    );
    expect(Directory('${laptop.path}/OffBeat').existsSync(), isFalse);
  });

  test('a strange new name keeps the song where it was', () async {
    final offered = (await syncWith(peer(), login(), '')).library.single;
    final old = File('${phone.path}/Big In Japan.mp3')
      ..writeAsBytesSync([1, 2, 3]);
    // As if a host had sent ".." as the song's name.
    final saved = await fetchSong(
      peer(),
      login(),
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

  test('the laptop answers its own phones, and others to pair', () async {
    final found = await findSyncHosts(
      phone: 'phone',
      port: 47299,
    ).first.timeout(const Duration(seconds: 5));
    expect(
      (found.name, found.port, found.id),
      ('Laptop', host.port, identity.id),
    );

    final unknown = findSyncHosts(phone: 'other', port: 47299);
    await expectLater(
      unknown.first.timeout(const Duration(seconds: 3)),
      throwsA(isA<TimeoutException>()),
    );
    asked = (_) {};
    final open = await findSyncHosts(
      phone: 'other',
      port: 47299,
    ).first.timeout(const Duration(seconds: 5));
    expect(open.id, identity.id);
  });

  test('a phone from before 1.8.0 is told to update', () async {
    asked = (_) {};
    final udp = await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
    final answer = Completer<String>();
    udp.listen((_) {
      final got = udp.receive();
      if (got != null) answer.complete(String.fromCharCodes(got.data));
    });
    udp.send('OFFBEAT?'.codeUnits, InternetAddress.loopbackIPv4, 47299);
    final text = await answer.future.timeout(const Duration(seconds: 3));
    udp.close();
    expect(text, endsWith('!Laptop'));
    final old = await Socket.connect(
      InternetAddress.loopbackIPv4,
      int.parse(text.split('!')[1]),
    );
    old.write('{"code":"0482","data":"old"}\n');
    final reply = String.fromCharCodes(await old.expand((d) => d).toList());
    expect(reply, contains('Update OffBeat'));
    expect(received, isEmpty);
  });

  test('pairing is remembered, and a broken file is no pairing', () async {
    final store = PairingStore(File('${phone.path}/pairing.json'));
    await store.save('me', phones);
    final saved = await store.load();
    expect((saved.me, saved.others.single.name), ('me', 'A34'));
    store.file.writeAsStringSync('{"me":');
    expect((await store.load()).others, isEmpty);
    // The laptop stays the same one after a restart.
    final again = await SyncIdentity.loadOrMake(
      File('${identities.path}/laptop.json'),
    );
    expect(again.id, identity.id);
  });
}

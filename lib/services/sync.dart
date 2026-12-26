import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import '../core/utils/friendly_error.dart';
import 'audio_fingerprint.dart';
import 'sync_pairing.dart';
import 'tag_writer.dart' show isAudioFile;

/// Syncing two OffBeat apps on the same Wi-Fi, without internet.
///
/// The laptop hosts: it answers "who's there?" broadcasts on [syncPort] and
/// takes connections on a TCP port of its own, only a few at a time until
/// they have shown who they are. Everything goes over TLS with a
/// certificate the laptop made itself: the phone learns it when the two
/// are paired (both screens show the same six digits, see
/// [pairingNumber]) and from then on talks to no other. The phone shows
/// the secret it gave the laptop while pairing, sends its data, and the
/// laptop sends its own back. Both sides then merge what they got.
const syncPort = 47231;

/// Asks carry the phone's id: a laptop only answers phones it is paired
/// with, or any while it is ready to pair.
const _ask = 'OFFBEAT2?';
const _answer = 'OFFBEAT2!';

/// OffBeat before 1.8.0, which synced with a 4-digit code and no
/// encryption: only told to update.
const _oldAsk = 'OFFBEAT?';
const _oldAnswer = 'OFFBEAT!';

/// Another OffBeat ready to sync; [id] is the SHA-256 of its certificate,
/// or null for one from before 1.8.0, which has to be updated first.
typedef SyncPeer = ({
  String name,
  InternetAddress address,
  int port,
  String? id,
});

/// Who a phone is to a laptop: its own id, the secret it gave the laptop,
/// and the laptop's certificate, the only one it talks to.
typedef SyncLogin = ({String phone, String secret, String laptop});

/// A song a phone wants without its singer: how to find it here.
typedef PartsRequest = ({
  String? audio,
  String file,
  String title,
  String artist,
});

/// A song taken apart: two .m4a files that together are the song.
typedef SongParts = ({String music, String singer});

/// A phone that wants to pair: [number] is what both screens must show.
/// [answer] says whether they do; [gone] completes when the phone gave up.
class PairRequest {
  PairRequest(this.name, this.number, this.gone);

  final String name;
  final String number;
  final Future<void> gone;
  final _answer = Completer<bool>();

  void answer(bool same) {
    if (!_answer.isCompleted) _answer.complete(same);
  }
}

/// One song of a device's library, as the other side sees it: [index]
/// asks the host for it, [file] is its name, for matching and saving.
typedef RemoteSong = ({
  int index,
  String file,
  String title,
  String artist,
  int size,
  DateTime modified,

  /// Its sound's fingerprint (audio_fingerprint.dart), to find it however
  /// it's named; null from an older OffBeat or a format it can't read.
  String? audio,
});

/// A song this device offers: its file and what it's called.
typedef LocalSong = ({String path, String title, String artist});

/// Something went wrong while syncing; [message] is for the user.
class SyncException implements Exception, UserFacingError {
  const SyncException(this.message);

  @override
  final String message;

  @override
  String toString() => message;
}

/// The laptop doesn't know this phone (any more).
class SyncForgottenException extends SyncException {
  const SyncForgottenException()
    : super('The laptop no longer knows this phone. Pair them again.');
}

/// The other side went away in the middle.
class SyncLostException extends SyncException {
  const SyncLostException() : super('The connection closed.');
}

/// The laptop side: answers broadcasts and takes syncs while running.
class SyncHost {
  SyncHost._(
    this._udp,
    this._server,
    this._oldServer,
    this._name,
    this._identity,
    this._phones,
    this._pairing,
    this._paired,
    this._parts,
    this._export,
    this._receive,
    this._library,
    this._inbox,
    this._received,
    this._replaced,
    this._activity,
  );

  final RawDatagramSocket _udp;
  final ServerSocket _server;

  /// Tells phones from before 1.8.0 to update.
  final ServerSocket _oldServer;
  final String _name;
  final SyncIdentity _identity;

  /// The phones paired with this laptop, as they are now.
  final List<Paired> Function() _phones;

  /// Asks the user about a phone that wants to pair; null when this isn't
  /// the moment (the Sync page is closed).
  final void Function(PairRequest request)? Function() _pairing;

  /// Told about a phone once paired; pairing is done when this is.
  final Future<void> Function(Paired phone) _paired;

  /// Takes a song apart for a phone.
  final Future<SongParts> Function(
    PartsRequest song,
    void Function(double progress) progress,
    Future<void> gone,
  )?
  _parts;
  final Future<String> Function() _export;
  final Future<void> Function(String data) _receive;
  final Future<List<LocalSong>> Function() _library;

  /// Where songs sent from the phone are saved.
  final String? _inbox;

  /// Told about each song saved in [_inbox].
  final void Function(String path)? _received;

  /// Told when a song was replaced and took the sender's file name.
  final void Function(String from, String to)? _replaced;

  /// Told about each request of a paired phone.
  final void Function()? _activity;

  /// The songs offered at the last sync; the phone asks for them by index.
  List<LocalSong> _offered = const [];

  /// The TCP port syncs come in on.
  int get port => _server.port;

  /// One phone pairs at a time.
  var _isPairing = false;

  /// How long the user may take to compare the numbers.
  static const pairingTime = Duration(minutes: 2);

  /// Connections that haven't shown who they are yet. A few at most, so
  /// strangers can't keep the laptop busy.
  static const maxWaiting = 4;
  var _waiting = 0;

  /// The first message must come within this, so a connection that never
  /// finishes it can't hold a place for ever.
  static const firstMessageTime = Duration(minutes: 3);

  /// Open connections, closed with the host.
  final _open = <Socket>{};
  var _stopping = false;

  /// Starts answering as [name]. [export] gives this side's data to send,
  /// [receive] merges the phone's.
  /// [library] lists the songs the phone may copy; songs it sends land in
  /// [inbox], and [received] hears of each.
  static Future<SyncHost> start({
    required String name,
    required Future<String> Function() export,
    required Future<void> Function(String data) receive,
    Future<List<LocalSong>> Function()? library,
    String? inbox,
    void Function(String path)? received,
    void Function(String from, String to)? replaced,
    void Function()? activity,
    required SyncIdentity identity,
    required List<Paired> Function() phones,
    required void Function(PairRequest request)? Function() pairing,
    required Future<void> Function(Paired phone) paired,
    Future<SongParts> Function(
      PartsRequest song,
      void Function(double progress) progress,
      Future<void> gone,
    )?
    parts,
    int port = syncPort,
  }) async {
    final server = await ServerSocket.bind(InternetAddress.anyIPv4, 0);
    final oldServer = await ServerSocket.bind(InternetAddress.anyIPv4, 0);
    final RawDatagramSocket udp;
    try {
      udp = await RawDatagramSocket.bind(InternetAddress.anyIPv4, port);
    } catch (_) {
      await server.close();
      await oldServer.close();
      rethrow;
    }
    final host = SyncHost._(
      udp,
      server,
      oldServer,
      name,
      identity,
      phones,
      pairing,
      paired,
      parts,
      export,
      receive,
      library ?? () async => const [],
      inbox,
      received,
      replaced,
      activity,
    );
    udp.listen((event) {
      if (event != RawSocketEvent.read) return;
      final datagram = udp.receive();
      if (datagram == null) return;
      final text = utf8.decode(datagram.data, allowMalformed: true);
      final String answer;
      if (text.startsWith(_ask)) {
        final phone = text.substring(_ask.length);
        if (pairing() == null && !phones().any((p) => p.id == phone)) return;
        answer = '$_answer${server.port}!${identity.id}!$name';
      } else if (text == _oldAsk && pairing() != null) {
        answer = '$_oldAnswer${oldServer.port}!$name';
      } else {
        return;
      }
      udp.send(utf8.encode(answer), datagram.address, datagram.port);
    });
    server.listen(host._serve);
    oldServer.listen(_tellOld);
    return host;
  }

  /// Answers whatever an OffBeat from before 1.8.0 asks.
  static Future<void> _tellOld(Socket socket) async {
    try {
      final conn = _Connection(socket);
      await conn.readMessage(limit: 8 << 20);
      conn.write({
        'error':
            'OffBeat on the laptop is newer. Update OffBeat on this phone '
            'to 1.8.1 to sync.',
      });
      await socket.flush();
      await socket.close();
    } catch (_) {
      // Gone already.
    } finally {
      socket.destroy();
    }
  }

  Future<void> _serve(Socket raw) async {
    if (_stopping || _waiting >= maxWaiting) {
      raw.destroy();
      return;
    }
    _waiting++;
    var waiting = true;
    void known() {
      if (waiting) _waiting--;
      waiting = false;
    }

    _open.add(raw);
    final Socket socket;
    try {
      socket = await SecureSocket.secureServer(
        raw,
        _identity.context,
      ).timeout(const Duration(seconds: 15));
    } catch (_) {
      // Not OffBeat, or gone.
      known();
      raw.destroy();
      return;
    } finally {
      _open.remove(raw);
    }
    if (_stopping) {
      known();
      socket.destroy();
      return;
    }
    _open.add(socket);
    // A connection that breaks says so here too; reading tells already.
    socket.done.ignore();
    final conn = _Connection(socket);
    try {
      final request = await conn.readMessage().timeout(firstMessageTime);
      // Stopped meanwhile.
      if (_stopping) return;
      if (request['pair'] case final String name) {
        if (_isPairing) {
          conn.write({'error': 'Another phone is pairing now. Try again.'});
          return;
        }
        _isPairing = true;
        known();
        try {
          await _pair(conn, name, request['phone'] as String);
        } finally {
          _isPairing = false;
        }
        return;
      }
      final secret = hashOf('${request['secret']}');
      if (!_phones().any(
        (p) => p.id == request['phone'] && p.secret == secret,
      )) {
        conn.write({'forgotten': true, 'error': 'Not paired'});
        return;
      }
      known();
      _activity?.call();
      switch (request) {
        // The phone wants a song without its singer.
        case {'parts': final Map<String, dynamic> song}:
          await _sendParts(conn, song);
        // The phone copies one of the offered songs.
        case {'get': final int index}:
          if (index < 0 || index >= _offered.length) {
            conn.write({'error': 'That song is gone'});
            return;
          }
          final file = File(_offered[index].path);
          conn.write({'size': await file.length()});
          await socket.addStream(file.openRead());
        // The phone sends a newer copy of one of the offered songs.
        case {'replace': final int index, 'size': final int size}:
          if (index < 0 || index >= _offered.length) {
            conn.write({'error': 'That song is gone'});
            return;
          }
          try {
            final old = _offered[index].path;
            final saved = await conn.receiveOver(
              old,
              size,
              name: request['name'] as String?,
            );
            conn.write({'ok': true});
            saved == old ? _received?.call(saved) : _replaced?.call(old, saved);
          } on FileSystemException {
            // Windows won't replace a file that is open, e.g. playing.
            conn.write({
              'error':
                  "${_baseName(_offered[index].path)} is in use there; "
                  'stop it and try again',
            });
          }
        // The phone sends a song.
        case {'put': final String name, 'size': final int size}:
          final inbox = _inbox;
          if (inbox == null) {
            conn.write({'error': "This device doesn't take songs"});
            return;
          }
          if (!isSyncableName(name)) {
            conn.write({'error': "$name isn't a song OffBeat plays"});
            return;
          }
          final saved = await conn.receiveFile(inbox, name, size);
          conn.write(
            saved == null
                ? {'error': '$name is already there, under that name'}
                : {'ok': true},
          );
          if (saved != null) _received?.call(saved);
        default:
          _offered = await _library();
          conn.write({
            'data': await _export(),
            'library': [
              for (final (i, song) in _offered.indexed)
                {
                  'index': i,
                  'file': _baseName(song.path),
                  'title': song.title,
                  'artist': song.artist,
                  'size': await _sizeOf(song.path),
                  'modified': await _modifiedOf(song.path),
                  'audio': await cachedFingerprint(song.path),
                },
            ],
          });
          await socket.flush();
          await _receive(request['data'] as String);
      }
    } catch (_) {
      // A broken or foreign connection; the phone shows its own error.
    } finally {
      known();
      _open.remove(socket);
      try {
        await socket.flush();
        await socket.close().timeout(const Duration(seconds: 5));
      } catch (_) {
        // Broken already.
      }
      socket.destroy();
    }
  }

  /// Pairs with the phone called [name]: both sides swap random numbers,
  /// the user compares the digits made of them on both screens, and the
  /// phone hands over its secret once it was told they match.
  Future<void> _pair(_Connection conn, String name, String phone) async {
    final ask = _pairing();
    if (ask == null) {
      conn.write({'error': 'Open Settings › Sync with phone on $_name first.'});
      return;
    }
    if (name.length > 100 || phone.length > 100) return;
    final mine = newSecret();
    conn.write({'commit': hashOf(mine)});
    final nonce = (await conn.readMessage())['nonce'] as String;
    conn.write({'nonce': mine});

    final gone = Completer<void>();
    final request = PairRequest(
      name,
      pairingNumber(
        certificate: _identity.id,
        phone: phone,
        phoneNonce: nonce,
        laptopNonce: mine,
      ),
      gone.future,
    );
    // The phone answers, or goes, while the user looks.
    final theirs = conn.readMessage(wait: pairingTime);
    theirs.then((_) {}, onError: (_) => request.answer(false)).ignore();
    try {
      ask(request);
      final same = await request._answer.future.timeout(
        pairingTime,
        onTimeout: () => false,
      );
      if (!same) {
        conn.write({'error': 'The laptop said no, so nothing was paired.'});
        return;
      }
      final secret = (await theirs)['secret'] as String;
      if (secret.length < 32) return;
      await _paired(
        Paired(
          id: phone,
          name: name,
          secret: hashOf(secret),
          since: DateTime.now(),
        ),
      );
      conn.write({'ok': true});
    } finally {
      gone.complete();
    }
  }

  /// Has [song] taken apart and sends both parts, with word of how far it
  /// is meanwhile. Stops when the phone goes.
  Future<void> _sendParts(_Connection conn, Map<String, dynamic> song) async {
    final make = _parts;
    if (make == null) {
      conn.write({'error': "This device can't make karaoke songs"});
      return;
    }
    final gone = conn.closed;
    var progress = 0.0;
    // Often enough that the phone knows the laptop is still there.
    final news = Timer.periodic(const Duration(seconds: 1), (_) {
      try {
        conn.write({'progress': progress});
      } catch (_) {
        // Closed meanwhile; [gone] stops the work.
      }
    });
    final SongParts parts;
    try {
      parts = await make(
        (
          audio: song['audio'] as String?,
          file: song['file'] as String,
          title: song['title'] as String,
          artist: song['artist'] as String,
        ),
        (done) => progress = done,
        gone,
      );
    } on SyncException catch (error) {
      news.cancel();
      conn.write({'error': error.message});
      return;
    } catch (_) {
      news.cancel();
      conn.write({'error': "The laptop couldn't take the singer out."});
      rethrow;
    } finally {
      news.cancel();
    }
    final files = [File(parts.music), File(parts.singer)];
    try {
      conn.write({
        'music': await files[0].length(),
        'singer': await files[1].length(),
      });
      for (final file in files) {
        await conn.socket.addStream(file.openRead());
      }
      await conn.socket.flush();
    } finally {
      for (final file in files) {
        await file.delete().catchError((_) => file);
      }
    }
  }

  /// Stops answering and closes every open connection, so none can still
  /// ask for or finish anything.
  Future<void> stop() async {
    _stopping = true;
    _udp.close();
    for (final socket in _open.toList()) {
      socket.destroy();
    }
    _open.clear();
    await _server.close();
    await _oldServer.close();
  }
}

/// The phone side: asks around for hosts every second while listened to,
/// as the phone with the id [phone].
Stream<SyncPeer> findSyncHosts({
  required String phone,
  int port = syncPort,
}) async* {
  final udp = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0)
    ..broadcastEnabled = true;
  final seen = <String>{};
  final found = StreamController<SyncPeer>();
  udp.listen(
    onError: (_) {
      // A send to a network that can't take it; the others still go out.
    },
    (event) {
      if (event != RawSocketEvent.read) return;
      final datagram = udp.receive();
      if (datagram == null) return;
      final text = utf8.decode(datagram.data, allowMalformed: true);
      final old = text.startsWith(_oldAnswer);
      if (!old && !text.startsWith(_answer)) return;
      final parts = text
          .substring(old ? _oldAnswer.length : _answer.length)
          .split('!');
      final tcpPort = int.tryParse(parts.first);
      if (tcpPort == null || (!old && parts.length < 3)) return;
      final address = datagram.address;
      void tell(SyncPeer peer) {
        if (!found.isClosed && seen.add('${address.address}:$tcpPort')) {
          found.add(peer);
        }
      }

      if (old) {
        // A new laptop answers the old question too: only one that has
        // nothing better to say is really old.
        Timer(const Duration(milliseconds: 1500), () {
          if (seen.any((s) => s.startsWith('${address.address}:'))) return;
          tell((
            name: parts.skip(1).join('!'),
            address: address,
            port: tcpPort,
            id: null,
          ));
        });
      } else {
        tell((
          name: parts.skip(2).join('!'),
          address: address,
          port: tcpPort,
          id: parts[1],
        ));
      }
    },
  );

  final targets = await _probeAddresses();
  // Once a laptop answers, only the broadcasts look for others: asking
  // every address each second kept the phone's Wi-Fi so busy that
  // connecting to the laptop took up to 2 s, sometimes past its wait.
  final broadcasts = [
    for (final target in targets)
      if (target.address.endsWith('.255')) target,
  ];
  void ask() {
    for (final target in seen.isEmpty ? targets : broadcasts) {
      for (final ask in ['$_ask$phone', _oldAsk]) {
        try {
          udp.send(utf8.encode(ask), target, port);
        } catch (_) {
          // That network can't broadcast; the others still can.
        }
      }
    }
  }

  ask();
  final timer = Timer.periodic(const Duration(seconds: 1), (_) => ask());
  try {
    yield* found.stream;
  } finally {
    timer.cancel();
    udp.close();
    await found.close();
  }
}

/// Pairs with [peer] as the phone [phone] called [name]. [confirm] shows
/// the number and says whether the laptop shows the same; its future
/// completes when the laptop has given up meanwhile. Returns the laptop to
/// remember, or null when they didn't match.
Future<Paired?> pairWith(
  SyncPeer peer, {
  required String phone,
  required String name,
  required Future<bool> Function(String number, Future<void> gone) confirm,
}) => _talk(peer, null, (conn) async {
  conn.write({'pair': name, 'phone': phone});
  final commit = (await conn.readMessage())['commit'] as String;
  final mine = newSecret();
  conn.write({'nonce': mine});
  final theirs = (await conn.readMessage())['nonce'] as String;
  final laptop = conn.certificate!;
  if (hashOf(theirs) != commit) {
    throw const SyncException('Pairing failed. Try again.');
  }
  final gone = Completer<void>();
  final answer = conn.readMessage(wait: SyncHost.pairingTime);
  answer
      .then(
        (_) {},
        onError: (_) {
          if (!gone.isCompleted) gone.complete();
        },
      )
      .ignore();
  final same = await confirm(
    pairingNumber(
      certificate: laptop,
      phone: phone,
      phoneNonce: mine,
      laptopNonce: theirs,
    ),
    gone.future,
  );
  // It said no, or went away, while the number was on screen.
  if (gone.isCompleted) await answer;
  if (!same) return null;
  final secret = newSecret();
  conn.write({'secret': secret});
  await answer;
  return Paired(
    id: laptop,
    name: peer.name,
    secret: secret,
    since: DateTime.now(),
  );
});

/// Gets [song] taken apart by [peer], into the files [music] and [singer].
/// [progress] is told how far the laptop is, then how far the copy is.
/// Completing [cancelled] stops it.
Future<void> fetchParts(
  SyncPeer peer,
  SyncLogin login,
  PartsRequest song, {
  required String music,
  required String singer,
  void Function(double making, double copying)? progress,
  Future<void>? cancelled,
}) => _talk(peer, login.laptop, cancelled: cancelled, (conn) async {
  conn.write({
    ..._who(login),
    'parts': {
      'audio': song.audio,
      'file': song.file,
      'title': song.title,
      'artist': song.artist,
    },
  });
  Map<String, dynamic> reply;
  while (true) {
    reply = await conn.readMessage();
    final making = reply['progress'];
    if (making is! num) break;
    progress?.call(making.toDouble(), 0);
  }
  final sizes = [reply['music'] as int, reply['singer'] as int];
  final total = sizes[0] + sizes[1];
  await conn.receiveOver(
    music,
    sizes[0],
    progress: (done, _) => progress?.call(1, done / total),
  );
  await conn.receiveOver(
    singer,
    sizes[1],
    progress: (done, _) => progress?.call(1, (sizes[0] + done) / total),
  );
});

/// How a phone starts every request.
Map<String, Object?> _who(SyncLogin login) => {
  'phone': login.phone,
  'secret': login.secret,
};

/// Sends [ours] to [peer]; returns the peer's data and the songs it
/// offers.
Future<({String data, List<RemoteSong> library})> syncWith(
  SyncPeer peer,
  SyncLogin login,
  String ours,
) => _talk(peer, login.laptop, (conn) async {
  conn.write({..._who(login), 'data': ours});
  final reply = await conn.readMessage();
  return (
    data: reply['data'] as String,
    library: [
      for (final item in reply['library'] as List? ?? const [])
        (
          index: item['index'] as int,
          file: item['file'] as String,
          title: item['title'] as String,
          artist: item['artist'] as String,
          size: item['size'] as int,
          modified: DateTime.fromMillisecondsSinceEpoch(
            item['modified'] as int? ?? 0,
          ),
          audio: item['audio'] as String?,
        ),
    ],
  );
});

/// Copies [song] from [peer] into [folder]; returns where it was saved.
/// Throws a [SyncException] when a file of that name is already there.
/// With [replacing], the copy goes over that file instead (the version of
/// the same song to keep), and takes the other side's name.
Future<String> fetchSong(
  SyncPeer peer,
  SyncLogin login,
  RemoteSong song,
  String folder, {
  String? replacing,
  void Function(int done, int total)? progress,
}) => _talk(peer, login.laptop, (conn) async {
  conn.write({..._who(login), 'get': song.index});
  final reply = await conn.readMessage();
  final size = reply['size'] as int;
  if (replacing != null) {
    return conn.receiveOver(
      replacing,
      size,
      name: song.file,
      progress: progress,
    );
  }
  final saved = await conn.receiveFile(
    folder,
    song.file,
    size,
    progress: progress,
  );
  if (saved == null) {
    throw SyncException('${song.file} is already there, under that name');
  }
  return saved;
});

/// Sends the song at [path] to [peer], which saves it in its inbox, or
/// over its offered song [replaces] (the version of the same song to keep),
/// which then takes this file's name.
Future<void> sendSong(
  SyncPeer peer,
  SyncLogin login,
  String path, {
  RemoteSong? replaces,
  void Function(int done, int total)? progress,
}) => _talk(peer, login.laptop, (conn) async {
  final file = File(path);
  final size = await file.length();
  conn.write({
    ..._who(login),
    if (replaces != null) ...{
      'replace': replaces.index,
      'name': _baseName(path),
    } else
      'put': _baseName(path),
    'size': size,
  });
  var done = 0;
  await conn.socket.addStream(
    file.openRead().map((chunk) {
      done += chunk.length;
      progress?.call(done, size);
      return chunk;
    }),
  );
  await conn.readMessage();
});

/// One request to [peer]: connects, runs [body], turns errors into words.
/// Only the laptop with the certificate [laptop] will do; null takes any,
/// for pairing.
Future<T> _talk<T>(
  SyncPeer peer,
  String? laptop,
  Future<T> Function(_Connection conn) body, {
  Future<void>? cancelled,
}) async {
  if (peer.id == null) {
    throw SyncException('Update OffBeat on ${peer.name} to 1.8.1 first.');
  }
  String? seen;
  final SecureSocket socket;
  try {
    final raw = await connectWithRetry(peer.address, peer.port);
    try {
      socket = await SecureSocket.secure(
        raw,
        // None are trusted, so the certificate always comes by here.
        context: SecurityContext(withTrustedRoots: false),
        onBadCertificate: (certificate) {
          seen = certificateId(certificate.der);
          return laptop == null || seen == laptop;
        },
      ).timeout(const Duration(seconds: 15));
    } catch (_) {
      raw.destroy();
      rethrow;
    }
  } on HandshakeException {
    throw SyncException(
      seen == null || seen == laptop
          ? "Couldn't set up a safe connection to ${peer.name}."
          : "${peer.name} isn't the laptop this phone was paired with, so "
                'nothing was sent. If you set OffBeat up again there, pair '
                'them again.',
    );
  } on SocketException {
    throw SyncException("Can't reach ${peer.name}. Is OffBeat open there?");
  } on TimeoutException {
    throw SyncException('${peer.name} stopped answering.');
  }
  // Broken connections are noticed while reading.
  socket.done.ignore();
  var stopped = false;
  cancelled?.then((_) {
    stopped = true;
    socket.destroy();
  }).ignore();
  SyncException broke() => SyncException(
    stopped
        ? 'Stopped'
        : 'The connection to ${peer.name} broke. Is OffBeat still open there?',
  );
  try {
    return await body(_Connection(socket)..certificate = seen);
  } on TimeoutException {
    throw SyncException('${peer.name} stopped answering.');
  } on SocketException {
    throw broke();
  } on SyncLostException {
    throw broke();
  } finally {
    socket.destroy();
  }
}

/// Connects to [address]:[port], trying [tries] times [pause] apart: a
/// phone whose Wi-Fi was just busy searching can miss the first try.
Future<Socket> connectWithRetry(
  InternetAddress address,
  int port, {
  int tries = 3,
  Duration pause = const Duration(seconds: 1),
}) async {
  for (var attempt = 1; ; attempt++) {
    try {
      return await Socket.connect(
        address,
        port,
        timeout: const Duration(seconds: 5),
      );
    } on SocketException {
      if (attempt >= tries) rethrow;
      await Future<void>.delayed(pause);
    }
  }
}

/// Where to ask: the general broadcast address, and on each Wi-Fi or
/// hotspot network its broadcast address plus every other address on it.
/// Broadcasts alone don't always arrive: with the laptop on the phone's
/// hotspot and the phone on mobile data, Android sends them to mobile data.
// ponytail: assumes /24 networks (what phones and home routers use), and
// skips mobile data by its interface name (rmnet, ccmni, ...).
Future<List<InternetAddress>> _probeAddresses() async {
  final addresses = {InternetAddress('255.255.255.255')};
  try {
    for (final interface in await NetworkInterface.list(
      type: InternetAddressType.IPv4,
    )) {
      if (RegExp(r'^(rmnet|ccmni|pdp|v4-rmnet|dummy|tun)')
          .hasMatch(interface.name)) {
        continue;
      }
      for (final address in interface.addresses) {
        final parts = address.address.split('.');
        if (parts.length != 4 || address.isLoopback) continue;
        final net = parts.take(3).join('.');
        addresses.add(InternetAddress('$net.255'));
        for (var host = 1; host < 255; host++) {
          if ('$net.$host' != address.address) {
            addresses.add(InternetAddress('$net.$host'));
          }
        }
      }
    }
  } catch (_) {
    // The general address alone, then.
  }
  return addresses.toList();
}

String _baseName(String path) => path.split(RegExp(r'[\\/]')).last;

/// Whether [name] can be saved as a synced song: a plain file name (no
/// folder, not hidden, not "." or "..") of a kind OffBeat plays.
bool isSyncableName(String name) =>
    name.isNotEmpty &&
    _baseName(name) == name &&
    !name.startsWith('.') &&
    isAudioFile(name);

/// The largest song a sync takes, and the largest message.
const _maxSongBytes = 4 << 30;
const _maxMessageBytes = 64 << 20;

Future<int> _modifiedOf(String path) async {
  try {
    return (await File(path).lastModified()).millisecondsSinceEpoch;
  } on FileSystemException {
    return 0;
  }
}

Future<int> _sizeOf(String path) async {
  try {
    return await File(path).length();
  } on FileSystemException {
    return 0;
  }
}

/// A socket carrying messages, each one line of JSON (JSON itself never
/// holds a raw newline), and the raw bytes of a song after a message.
class _Connection {
  _Connection(this.socket) : _incoming = StreamIterator(socket);

  final Socket socket;
  final StreamIterator<Uint8List> _incoming;

  /// The other side's certificate, on the phone.
  String? certificate;

  /// Completes when the other side goes, for when nothing more is to come
  /// from it.
  late final Future<void> closed = _incoming.moveNext().then(
    (_) {},
    onError: (_) {},
  );
  var _buffer = Uint8List(0);

  void write(Map<String, Object?> message) =>
      socket.write('${jsonEncode(message)}\n');

  Future<bool> _more([Duration wait = const Duration(seconds: 30)]) async {
    if (!await _incoming.moveNext().timeout(wait)) {
      return false;
    }
    _buffer = _buffer.isEmpty
        ? _incoming.current
        : (BytesBuilder(copy: false)
                ..add(_buffer)
                ..add(_incoming.current))
              .takeBytes();
    return true;
  }

  /// The next message; an error message from the other side is thrown.
  /// One longer than [limit] ends the connection, and so does silence for
  /// [wait].
  Future<Map<String, dynamic>> readMessage({
    int limit = _maxMessageBytes,
    Duration wait = const Duration(seconds: 30),
  }) async {
    // The line so far, kept in pieces: joining every chunk as it came
    // would copy a long message over and over.
    final line = BytesBuilder(copy: false);
    while (true) {
      final end = _buffer.indexOf(10);
      if (end >= 0) {
        line.add(Uint8List.sublistView(_buffer, 0, end));
        _buffer = Uint8List.sublistView(_buffer, end + 1);
        final message =
            jsonDecode(utf8.decode(line.takeBytes())) as Map<String, dynamic>;
        if (message['forgotten'] == true) throw const SyncForgottenException();
        if (message['error'] case final String error) {
          throw SyncException(error);
        }
        return message;
      }
      line.add(_buffer);
      _buffer = Uint8List(0);
      if (line.length > limit) {
        throw const SyncException('The other side sent too much at once.');
      }
      if (!await _more(wait)) {
        throw const SyncLostException();
      }
    }
  }

  /// Saves the next [size] bytes as [name] in [folder], or returns null
  /// without reading when a file of that name is there already. Written
  /// beside it first, so a broken connection leaves no half song.
  Future<String?> receiveFile(
    String folder,
    String name,
    int size, {
    void Function(int done, int total)? progress,
  }) async {
    final safe = _baseName(name);
    if (!isSyncableName(safe)) {
      throw SyncException("$safe isn't a song OffBeat plays");
    }
    final target = File('$folder${Platform.pathSeparator}$safe');
    if (await target.exists()) return null;
    await Directory(folder).create(recursive: true);
    return receiveOver(target.path, size, progress: progress);
  }

  /// Saves the next [size] bytes at [path], over the file there if any.
  /// With [name], the file is renamed to it in the same folder, unless
  /// another file already has that name. Returns where it was saved.
  Future<String> receiveOver(
    String path,
    int size, {
    String? name,
    void Function(int done, int total)? progress,
  }) async {
    if (size < 0 || size > _maxSongBytes) {
      throw const SyncException("That song's size doesn't look right.");
    }
    final target = File(path);
    var saveAs = path;
    if (name != null && isSyncableName(name) && name != _baseName(path)) {
      final renamed =
          '${path.substring(0, path.length - _baseName(path).length)}$name';
      // Only a change of case on Windows is the same file.
      if (!await File(renamed).exists() ||
          renamed.toLowerCase() == path.toLowerCase()) {
        saveAs = renamed;
      }
    }
    // A name of its own, so no file already there is written over.
    final part = File(
      '${target.path}.${Random().nextInt(1 << 32).toRadixString(16)}.part',
    );
    await part.create(exclusive: true);
    final sink = part.openWrite();
    var done = 0;
    try {
      while (done < size) {
        if (_buffer.isEmpty && !await _more()) {
          throw const SyncLostException();
        }
        final take = min(size - done, _buffer.length);
        sink.add(Uint8List.sublistView(_buffer, 0, take));
        _buffer = Uint8List.sublistView(_buffer, take);
        done += take;
        progress?.call(done, size);
      }
      await sink.close();
      if (saveAs == path || saveAs.toLowerCase() == path.toLowerCase()) {
        // Same file (or only its case changes): the copy goes over it.
        if (saveAs != path) await target.delete();
        await part.rename(saveAs);
      } else {
        // A new name: the copy is in place before the old file goes, so
        // a failure never leaves neither.
        await part.rename(saveAs);
        await target.delete();
      }
      return saveAs;
    } catch (_) {
      await sink.close().catchError((Object _) {});
      if (await part.exists()) await part.delete();
      rethrow;
    }
  }
}

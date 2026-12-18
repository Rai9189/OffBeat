import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import '../core/utils/friendly_error.dart';
import 'audio_fingerprint.dart';
import 'tag_writer.dart' show isAudioFile;

/// Syncing two OffBeat apps on the same Wi-Fi, without internet.
///
/// The laptop hosts: it answers "who's there?" broadcasts on [syncPort] and
/// takes connections on a TCP port of its own, only a few at a time until
/// they have given the right code. The phone finds
/// it, sends a 4-digit code and its data; the laptop sends its data back.
/// Both sides then merge what they got. Plain sockets, not HTTP: Android
/// refuses plain HTTP, and this never leaves the local network.
const syncPort = 47231;

const _ask = 'OFFBEAT?';
const _answer = 'OFFBEAT!';

/// Another OffBeat ready to sync.
typedef SyncPeer = ({String name, InternetAddress address, int port});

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

/// A fresh 4-digit code, e.g. "0482".
String newSyncCode() =>
    Random.secure().nextInt(10000).toString().padLeft(4, '0');

/// The laptop side: answers broadcasts and takes syncs while running.
class SyncHost {
  SyncHost._(
    this._udp,
    this._server,
    this.code,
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
  final Future<String> Function() _export;
  final Future<void> Function(String data) _receive;
  final Future<List<LocalSong>> Function() _library;

  /// Where songs sent from the phone are saved.
  final String? _inbox;

  /// Told about each song saved in [_inbox].
  final void Function(String path)? _received;

  /// Told when a song was replaced and took the sender's file name.
  final void Function(String from, String to)? _replaced;

  /// Told about each request with the right code, e.g. to stay on.
  final void Function()? _activity;

  /// The songs offered at the last sync; the phone asks for them by index.
  List<LocalSong> _offered = const [];

  /// The code the phone has to type.
  final String code;

  /// The TCP port syncs come in on.
  int get port => _server.port;

  var _wrongCodes = 0;

  /// Too many wrong codes stop the host; someone may be guessing.
  static const maxWrongCodes = 5;

  /// Connections that haven't given the right code yet. A few at most, so
  /// guesses can't be sent all at once past [maxWrongCodes].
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
    String? code,
    int port = syncPort,
  }) async {
    final server = await ServerSocket.bind(InternetAddress.anyIPv4, 0);
    final RawDatagramSocket udp;
    try {
      udp = await RawDatagramSocket.bind(InternetAddress.anyIPv4, port);
    } catch (_) {
      await server.close();
      rethrow;
    }
    final host = SyncHost._(
      udp,
      server,
      code ?? newSyncCode(),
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
      if (datagram == null ||
          utf8.decode(datagram.data, allowMalformed: true) != _ask) {
        return;
      }
      udp.send(
        utf8.encode('$_answer${server.port}!$name'),
        datagram.address,
        datagram.port,
      );
    });
    server.listen(host._serve);
    return host;
  }

  /// Fires when the host stopped by itself (too many wrong codes).
  final _stopped = Completer<void>();
  Future<void> get stoppedByItself => _stopped.future;

  Future<void> _serve(Socket socket) async {
    if (_stopping || _waiting >= maxWaiting) {
      socket.destroy();
      return;
    }
    _open.add(socket);
    _waiting++;
    var waiting = true;
    final conn = _Connection(socket);
    try {
      final request = await conn.readMessage().timeout(firstMessageTime);
      // Stopped meanwhile, e.g. by too many wrong codes on other connections.
      if (_stopping) return;
      if (request['code'] != code) {
        conn.write({'error': 'Wrong code'});
        if (++_wrongCodes >= maxWrongCodes) {
          // The phone hears "Wrong code" before every connection closes.
          await socket.flush().catchError((Object _) {});
          await stop();
          if (!_stopped.isCompleted) _stopped.complete();
        }
        return;
      }
      _waiting--;
      waiting = false;
      _activity?.call();
      switch (request) {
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
      if (waiting) _waiting--;
      _open.remove(socket);
      await socket.flush().catchError((Object _) {});
      await socket.close();
    }
  }

  /// Stops answering and closes every open connection, so none can still
  /// try a code or finish a transfer.
  Future<void> stop() async {
    _stopping = true;
    _udp.close();
    for (final socket in _open.toList()) {
      socket.destroy();
    }
    _open.clear();
    await _server.close();
  }
}

/// The phone side: asks around for hosts every second while listened to.
Stream<SyncPeer> findSyncHosts({int port = syncPort}) async* {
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
      if (!text.startsWith(_answer)) return;
      final [portText, ...nameParts] = text
          .substring(_answer.length)
          .split('!');
      final tcpPort = int.tryParse(portText);
      if (tcpPort == null) return;
      final peer = (
        name: nameParts.join('!'),
        address: datagram.address,
        port: tcpPort,
      );
      if (seen.add('${peer.address.address}:$tcpPort')) found.add(peer);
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
      try {
        udp.send(utf8.encode(_ask), target, port);
      } catch (_) {
        // That network can't broadcast; the others still can.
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

/// Sends [ours] to [peer] with [code]; returns the peer's data and the
/// songs it offers.
Future<({String data, List<RemoteSong> library})> syncWith(
  SyncPeer peer,
  String code,
  String ours,
) => _talk(peer, (conn) async {
  conn.write({'code': code, 'data': ours});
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
  String code,
  RemoteSong song,
  String folder, {
  String? replacing,
  void Function(int done, int total)? progress,
}) => _talk(peer, (conn) async {
  conn.write({'code': code, 'get': song.index});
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
  String code,
  String path, {
  RemoteSong? replaces,
  void Function(int done, int total)? progress,
}) => _talk(peer, (conn) async {
  final file = File(path);
  final size = await file.length();
  conn.write({
    'code': code,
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
Future<T> _talk<T>(
  SyncPeer peer,
  Future<T> Function(_Connection conn) body,
) async {
  final Socket socket;
  try {
    socket = await connectWithRetry(peer.address, peer.port);
  } on SocketException {
    throw SyncException("Can't reach ${peer.name}. Is Sync still open there?");
  }
  try {
    return await body(_Connection(socket));
  } on TimeoutException {
    throw SyncException('${peer.name} stopped answering.');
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
  var _buffer = Uint8List(0);

  void write(Map<String, Object?> message) =>
      socket.write('${jsonEncode(message)}\n');

  Future<bool> _more() async {
    if (!await _incoming.moveNext().timeout(const Duration(seconds: 30))) {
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
  /// One longer than [_maxMessageBytes] ends the connection.
  Future<Map<String, dynamic>> readMessage() async {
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
        if (message['error'] case final String error) {
          throw SyncException(error);
        }
        return message;
      }
      line.add(_buffer);
      _buffer = Uint8List(0);
      if (line.length > _maxMessageBytes) {
        throw const SyncException('The other side sent too much at once.');
      }
      if (!await _more()) throw const SyncException('The connection closed.');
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
          throw const SyncException('The connection closed mid-song.');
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

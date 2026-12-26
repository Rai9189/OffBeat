import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/utils/friendly_error.dart';
import '../core/utils/problem_log.dart';
import '../models/song.dart';
import '../services/audio_fingerprint.dart';
import '../services/audio_permission.dart';
import '../services/library_scanner.dart';
import '../services/playlist_transfer.dart';
import '../services/phone_karaoke.dart';
import '../services/sync.dart';
import '../services/sync.dart' as sync show pairWith, syncWith;
import '../services/sync_pairing.dart';
import 'database_provider.dart';
import 'karaoke_provider.dart';
import 'library_provider.dart';
import 'player_provider.dart';
import 'restore_provider.dart';

/// Where songs from the other device go unless changed: Music/OffBeat.
String get defaultInbox => Platform.isAndroid
    ? '/storage/emulated/0/Music/OffBeat'
    : '${Platform.environment['USERPROFILE']}\\Music\\OffBeat';

/// Where downloads and songs from the other device go: [defaultInbox], or
/// on the laptop the folder chosen in Settings › Library.
final inboxProvider = NotifierProvider<Inbox, String>(Inbox.new);

class Inbox extends Notifier<String> {
  late final Future<void> _loaded = _load();

  @override
  String build() {
    _loaded.ignore();
    return defaultInbox;
  }

  Future<void> _load() async {
    if (Platform.isAndroid) return;
    final saved = await ref
        .read(settingsRepositoryProvider)
        .getDownloadFolder();
    if (saved != null && ref.mounted) state = saved;
  }

  /// The folder, once the saved choice is read.
  Future<String> get folder async {
    await _loaded;
    return state;
  }

  /// Sends what comes next to [folder], and adds it to the library. Songs
  /// already in the old folder stay where they are.
  Future<void> set(String folder) async {
    await _loaded;
    state = folder;
    await ref.read(settingsRepositoryProvider).setDownloadFolder(folder);
    await ref.read(libraryProvider.notifier).includeFolder(folder);
  }
}

/// What sync is doing, for the Sync page and the small indicators outside
/// it. Lives as long as the app, so leaving the page doesn't stop a copy
/// or close the laptop to the phone.
class SyncState {
  const SyncState({
    this.hosting = false,
    this.ready = true,
    this.paired = const [],
    this.pairing,
    this.forPhone,
    this.peers = const [],
    this.searching = false,
    this.peer,
    this.syncedAt,
    this.busy = false,
    this.message,
    this.onlyThere = const [],
    this.onlyHere = const [],
    this.changed = const [],
    this.progress,
  });

  /// The laptop answers its phones now.
  final bool hosting;

  /// The laptop does so whenever OffBeat is open, not only on the Sync
  /// page. Saved.
  final bool ready;

  /// The devices paired with this one.
  final List<Paired> paired;

  /// A phone that wants to pair with this laptop, waiting for the user.
  final PairRequest? pairing;

  /// "Karaoke for your phone · Sign 40%" while the laptop makes one.
  final String? forPhone;

  /// Laptops found on this network, and whether the phone still looks.
  final List<SyncPeer> peers;
  final bool searching;

  /// The laptop last synced with, and when.
  final SyncPeer? peer;
  final DateTime? syncedAt;

  final bool busy;
  final String? message;

  /// Songs only the other side has, and songs only this side has.
  final List<RemoteSong> onlyThere;
  final List<Song> onlyHere;

  /// Songs both sides have under the same file name, but different (edited
  /// on one side). Nothing is replaced until the user picks them.
  final List<ChangedSong> changed;

  /// "Copying 2 of 5 · Sign 40%" while songs move, else null.
  final String? progress;

  SyncState copyWith({
    bool? hosting,
    bool? ready,
    List<Paired>? paired,
    PairRequest? Function()? pairing,
    String? Function()? forPhone,
    List<SyncPeer>? peers,
    bool? searching,
    SyncPeer? Function()? peer,
    DateTime? Function()? syncedAt,
    bool? busy,
    String? Function()? message,
    List<RemoteSong>? onlyThere,
    List<Song>? onlyHere,
    List<ChangedSong>? changed,
    String? Function()? progress,
  }) => SyncState(
    hosting: hosting ?? this.hosting,
    ready: ready ?? this.ready,
    paired: paired ?? this.paired,
    pairing: pairing == null ? this.pairing : pairing(),
    forPhone: forPhone == null ? this.forPhone : forPhone(),
    peers: peers ?? this.peers,
    searching: searching ?? this.searching,
    peer: peer == null ? this.peer : peer(),
    syncedAt: syncedAt == null ? this.syncedAt : syncedAt(),
    busy: busy ?? this.busy,
    message: message == null ? this.message : message(),
    onlyThere: onlyThere ?? this.onlyThere,
    onlyHere: onlyHere ?? this.onlyHere,
    changed: changed ?? this.changed,
    progress: progress == null ? this.progress : progress(),
  );
}

/// A song both sides have, but not the same file: [theirsNewer] tells
/// which copy was changed last, the one an update keeps unless the user
/// picks the other.
typedef ChangedSong = ({
  Song mine,
  DateTime mineModified,
  RemoteSong theirs,
  bool theirsNewer,
});

/// One of this device's songs, for [compareLibraries]: its file size, last
/// change and sound's fingerprint.
typedef MySong = ({Song song, int size, DateTime modified, String? audio});

/// Which songs only one side has, and which both have but differ. The same
/// song is the same sound (its fingerprint), else the same file name, else
/// the same title and artist. It differs when the files aren't the same
/// size, or are named differently.
({List<RemoteSong> onlyThere, List<Song> onlyHere, List<ChangedSong> changed})
compareLibraries(List<MySong> mine, List<RemoteSong> theirs) {
  String byTags(String title, String artist) =>
      '${title.trim().toLowerCase()}\u0000${artist.trim().toLowerCase()}';
  String name(String path) => p.basename(path).toLowerCase();
  final myFiles = <String, MySong>{};
  final mySounds = <String, MySong>{};
  for (final m in mine) {
    myFiles.putIfAbsent(name(m.song.path), () => m);
    if (m.audio case final audio?) mySounds.putIfAbsent(audio, () => m);
  }
  final myTags = {for (final m in mine) byTags(m.song.title, m.song.artist)};
  final theirTags = {for (final s in theirs) byTags(s.title, s.artist)};

  final paired = <String>{};
  final changed = <ChangedSong>[];
  final unpaired = <RemoteSong>[];
  for (final s in theirs) {
    final m =
        (s.audio == null ? null : mySounds[s.audio]) ??
        myFiles[s.file.toLowerCase()];
    if (m == null || paired.contains(m.song.path)) {
      unpaired.add(s);
      continue;
    }
    paired.add(m.song.path);
    final renamed = name(m.song.path) != s.file.toLowerCase();
    if (s.size > 0 && (m.size != s.size || renamed)) {
      changed.add((
        mine: m.song,
        mineModified: m.modified,
        theirs: s,
        theirsNewer: s.modified.isAfter(m.modified),
      ));
    }
  }
  return (
    onlyThere: [
      for (final s in unpaired)
        if (!myTags.contains(byTags(s.title, s.artist))) s,
    ],
    onlyHere: [
      for (final m in mine)
        if (!paired.contains(m.song.path) &&
            !theirTags.contains(byTags(m.song.title, m.song.artist)))
          m.song,
    ],
    changed: changed,
  );
}

final syncProvider = NotifierProvider<SyncSession, SyncState>(SyncSession.new);

class SyncSession extends Notifier<SyncState> {
  SyncHost? _host;
  StreamSubscription<SyncPeer>? _search;

  /// Ends the search, which keeps Wi-Fi awake, if nothing comes of it.
  Timer? _searchLimit;

  /// How long the phone looks for laptops before giving up.
  static const searchLimit = Duration(minutes: 2);
  Timer? _rescan;
  final _received = <String>{};

  /// Where pairing is kept, and this device's own id in it.
  late final Future<PairingStore> _store = () async {
    final support = (await getApplicationSupportDirectory()).path;
    return PairingStore(File(p.join(support, 'sync_pairing.json')));
  }();
  late final Future<String> _me = _load();

  /// The Sync page is open on the laptop: phones may pair.
  bool _pageOpen = false;

  /// Starting or stopping the laptop's side, one after the other.
  Future<void> _hosting = Future.value();

  @override
  SyncState build() {
    ref.onDispose(() {
      _host?.stop();
      _search?.cancel();
      _searchLimit?.cancel();
      _rescan?.cancel();
    });
    _me.then((_) => _follow()).ignore();
    return const SyncState();
  }

  Future<String> _load() async {
    final store = await _store;
    final saved = await store.load();
    // The id is made the first time: keep it.
    if (!await store.file.exists()) await store.save(saved.me, saved.others);
    final ready = await ref.read(settingsRepositoryProvider).getSyncReady();
    if (ref.mounted) {
      state = state.copyWith(paired: saved.others, ready: ready);
    }
    return saved.me;
  }

  Future<void> _setPaired(List<Paired> paired) async {
    state = state.copyWith(paired: paired);
    await (await _store).save(await _me, paired);
  }

  /// Forgets [device]: the two have to be paired again to sync.
  Future<void> forget(Paired device) async {
    await _me;
    await _setPaired([
      for (final other in state.paired)
        if (other.id != device.id) other,
    ]);
    if (state.peer?.id == device.id) {
      state = state.copyWith(
        peer: () => null,
        syncedAt: () => null,
        message: () => null,
        onlyThere: const [],
        onlyHere: const [],
        changed: const [],
      );
    }
    await _follow();
  }

  void _say(String? message) => state = state.copyWith(message: () => message);

  /// This side's data: everything but settings, which stay per device.
  Future<String> _export() =>
      PlaylistTransfer(ref.read(databaseProvider))
          .exportJson(everything: true, settings: false);

  String _synced(ImportResult result, String with_) => restoreMessage(
    result,
    done: 'Synced with $with_: got',
    nothing: 'Synced with $with_: already up to date',
  );

  /// The library as shown, read fresh from the database (right after a
  /// copy the shown list may not have caught up), without songs whose file
  /// is gone (e.g. deleted in a file manager since the last scan), so the
  /// other side offers to send them again.
  Future<List<Song>> _library() async {
    final shown = visibleSongs(
      await ref.read(songRepositoryProvider).getAll(),
      ref.read(hiddenSongsProvider),
      ref.read(hiddenFoldersProvider),
    );
    final there = await Future.wait(shown.map((s) => File(s.path).exists()));
    return [
      for (final (i, song) in shown.indexed)
        if (there[i]) song,
    ];
  }

  /// After files were replaced by newer copies: reads their tags again, and
  /// lets the player know when one of them is queued.
  /// A song replaced under another name ([from] is now [to]): its
  /// favorite, playlists, plays and settings go along, as for a rename in
  /// Edit song.
  Future<void> _adopt(String from, String to) async {
    await moveSongSettings(ref, from, to);
    final fresh = LibraryScanner.readSong(to, coverDir: await coverCacheDir());
    await ref.read(songRepositoryProvider).update(fresh, oldPath: from);
    await ref.read(audioHandlerProvider).replaceSong(from, fresh);
  }

  Future<void> _reread(Iterable<String> paths) async {
    await ref.read(libraryProvider.notifier).rescan();
    final songs = await ref.read(songRepositoryProvider).getAll();
    final handler = ref.read(audioHandlerProvider);
    for (final path in paths) {
      final fresh = songs.where((s) => s.path == path).firstOrNull;
      if (fresh != null) await handler.replaceSong(path, fresh);
    }
  }

  // The laptop side.

  /// The laptop's Sync page opened or closed.
  Future<void> setPageOpen(bool open) async {
    _pageOpen = open;
    await _me.catchError((_) => '');
    await _follow();
  }

  /// Answers the paired phones whenever OffBeat is open, or not. Saved.
  Future<void> setReady(bool ready) async {
    state = state.copyWith(ready: ready);
    await ref.read(settingsRepositoryProvider).setSyncReady(ready);
    await _follow();
  }

  /// Starts or stops the laptop's side, whichever is due.
  Future<void> _follow() => _hosting = _hosting.then((_) async {
    if (Platform.isAndroid || !ref.mounted) return;
    final wanted = _pageOpen || (state.ready && state.paired.isNotEmpty);
    if (wanted && _host == null) {
      await _startHost();
    } else if (!wanted && _host != null) {
      await _stopHost();
    }
  });

  Future<void> _startHost() async {
    // Read once: a folder changed while it runs counts from the next start.
    final inbox = await ref.read(inboxProvider.notifier).folder;
    try {
      final support = (await getApplicationSupportDirectory()).path;
      final host = await SyncHost.start(
        identity: await SyncIdentity.loadOrMake(
          File(p.join(support, 'sync_identity.json')),
        ),
        phones: () => state.paired,
        pairing: () => _pageOpen ? _askToPair : null,
        paired: (phone) async {
          await _setPaired([
            for (final other in state.paired)
              if (other.id != phone.id) other,
            phone,
          ]);
          _say('Paired with ${phone.name}');
        },
        parts: _makeParts,
        name: Platform.localHostname,
        export: _export,
        receive: (data) async {
          final result = await ref.read(restorerProvider)(data, synced: true);
          _say(_synced(result, 'phone'));
        },
        library: () async => [
          for (final song in await _library())
            (path: song.path, title: song.title, artist: song.artist),
        ],
        inbox: inbox,
        replaced: (from, to) async {
          _say('Got ${p.basename(to)} from the phone');
          await _adopt(from, to);
          _received.add(to);
          _rescan?.cancel();
          _rescan = Timer(const Duration(seconds: 2), () async {
            final paths = {..._received};
            _received.clear();
            await ref.read(libraryProvider.notifier).includeFolder(inbox);
            await _reread(paths);
          });
        },
        received: (path) {
          _say('Got ${p.basename(path)} from the phone');
          _received.add(path);
          // Once the songs stop coming, they join the library (and
          // replaced ones are read again).
          _rescan?.cancel();
          _rescan = Timer(const Duration(seconds: 2), () async {
            final paths = {..._received};
            _received.clear();
            await ref.read(libraryProvider.notifier).includeFolder(inbox);
            await _reread(paths);
          });
        },
      );
      if (!ref.mounted) {
        await host.stop();
        return;
      }
      _host = host;
      state = state.copyWith(hosting: true, message: () => null);
    } on SocketException catch (error) {
      logProblem('Starting sync', error).ignore();
      if (_pageOpen) {
        _say(
          "Can't wait for the phone: is OffBeat already open in another "
          'window?',
        );
      }
    } catch (error) {
      logProblem('Starting sync', error).ignore();
      if (_pageOpen) _say(failureMessage("Couldn't turn on sync.", error));
    }
  }

  Future<void> _stopHost() async {
    final host = _host;
    _host = null;
    state = state.copyWith(hosting: false);
    await host?.stop();
  }

  /// The user looked at both screens: whether the numbers are the same.
  void answerPairing(PairRequest request, bool same) {
    request.answer(same);
    if (!ref.mounted || state.pairing != request) return;
    state = state.copyWith(
      pairing: () => null,
      message: () => same ? 'Now press Same number on ${request.name}' : null,
    );
  }

  void _askToPair(PairRequest request) {
    state = state.copyWith(pairing: () => request, message: () => null);
    request.gone.then((_) {
      if (ref.mounted && state.pairing == request) {
        state = state.copyWith(pairing: () => null);
      }
    });
  }

  /// Finds the song a phone asks for (the same sound, else the same file
  /// name, else the same title and artist) and has it taken apart.
  Future<SongParts> _makeParts(
    PartsRequest wanted,
    void Function(double progress) progress,
    Future<void> gone,
  ) async {
    final songs = await _library();
    Song? found;
    if (wanted.audio != null) {
      for (final song in songs) {
        if (await cachedFingerprint(song.path) == wanted.audio) {
          found = song;
          break;
        }
      }
    }
    String low(String text) => text.trim().toLowerCase();
    found ??=
        songs
            .where((s) => low(p.basename(s.path)) == low(wanted.file))
            .firstOrNull ??
        songs
            .where(
              (s) =>
                  low(s.title) == low(wanted.title) &&
                  low(s.artist) == low(wanted.artist),
            )
            .firstOrNull;
    if (found == null) {
      throw SyncException(
        '"${wanted.title}" isn\'t on ${Platform.localHostname}. Send it '
        'there with Sync first.',
      );
    }
    final song = found;
    void show(String text) {
      if (ref.mounted) state = state.copyWith(forPhone: () => text);
    }

    final (files, model) = await ref.read(karaokeSetupProvider);
    try {
      if (!await model.ready) {
        show('Getting the karaoke model');
        try {
          await (_modelDownload ??= model.download().whenComplete(() {
            _modelDownload = null;
          }));
        } catch (_) {
          throw const SyncException(
            "The laptop couldn't download the karaoke model. Check its "
            'internet and try again.',
          );
        }
      }
      show('Karaoke for your phone · ${song.title}');
      return await makeParts(
        files,
        song.path,
        Directory(p.join(Directory.systemTemp.path, 'offbeat_for_phone')),
        model: model.path,
        gone: gone,
        progress: (done) {
          progress(done);
          show(
            'Karaoke for your phone · ${song.title} '
            '${(done * 100).floor()}%',
          );
        },
      );
    } on SyncException {
      rethrow;
    } catch (error) {
      logProblem('Karaoke for the phone of "${song.path}"', error).ignore();
      rethrow;
    } finally {
      if (ref.mounted) state = state.copyWith(forPhone: () => null);
      // Up to 2 GB; it loads again in a few seconds.
      files.release().ignore();
    }
  }

  Future<void>? _modelDownload;

  // The phone side.

  /// Looks for laptops until one has synced, [stopSearch], or
  /// [searchLimit] passes.
  Future<void> startSearch() async {
    if (_search != null || state.searching) return;
    state = state.copyWith(searching: true, peers: const []);
    final me = await _me;
    if (!ref.mounted || !state.searching) return;
    _search = findSyncHosts(phone: me).listen(
      (peer) => state = state.copyWith(peers: [...state.peers, peer]),
      onError: (_) => _say("Can't search this network. Is Wi-Fi on?"),
    );
    _searchLimit = Timer(searchLimit, stopSearch);
  }

  void stopSearch() {
    _searchLimit?.cancel();
    _searchLimit = null;
    _search?.cancel();
    _search = null;
    state = state.copyWith(searching: false);
  }

  Paired? pairedWith(SyncPeer peer) =>
      state.paired.where((other) => other.id == peer.id).firstOrNull;

  /// What this phone shows [peer], or null when they aren't paired.
  Future<SyncLogin?> _loginFor(SyncPeer peer) async {
    final me = await _me;
    final laptop = pairedWith(peer);
    if (laptop == null) return null;
    return (phone: me, secret: laptop.secret, laptop: laptop.id);
  }

  /// Pairs with [peer]; [confirm] shows the number (see [sync.pairWith]).
  /// Says whether they are paired now.
  Future<bool> pairWith(
    SyncPeer peer,
    Future<bool> Function(String number, Future<void> gone) confirm,
  ) async {
    stopSearch();
    state = state.copyWith(busy: true, message: () => null);
    try {
      final laptop = await sync.pairWith(
        peer,
        phone: await _me,
        name: await _phoneName(),
        confirm: (number, gone) async {
          final same = await confirm(number, gone);
          if (same) _say('Now press Same number on ${peer.name}');
          return same;
        },
      );
      if (laptop == null) {
        _say('Not paired: both screens have to show the same number.');
        return false;
      }
      await _setPaired([
        for (final other in state.paired)
          if (other.id != laptop.id) other,
        laptop,
      ]);
      _say('Paired with ${peer.name}');
      return true;
    } on SyncException catch (error) {
      _say(error.message);
    } catch (error) {
      _say(failureMessage("Couldn't pair.", error));
    } finally {
      state = state.copyWith(busy: false);
    }
    return false;
  }

  /// The laptop has forgotten this phone: so does the phone.
  Future<void> _forgottenBy(SyncPeer peer) async {
    if (pairedWith(peer) case final laptop?) await forget(laptop);
  }

  /// Gets the parts of the song at [path] from a paired laptop on this
  /// Wi-Fi (see phone_karaoke.dart).
  Future<void> getParts(
    String path, {
    required String music,
    required String singer,
    required Future<void> cancelled,
    void Function(double progress)? progress,
  }) async {
    await _me;
    if (state.paired.isEmpty) {
      throw const SyncException(
        'Pair this phone with your laptop first, in Settings › Sync with '
        'laptop: it takes the singer out.',
      );
    }
    final song = (await ref.read(songRepositoryProvider).getAll())
        .where((s) => s.path == path)
        .firstOrNull;
    final wanted = (
      audio: await cachedFingerprint(path),
      file: p.basename(path),
      title: song?.title ?? p.basenameWithoutExtension(path),
      artist: song?.artist ?? '',
    );
    final peer = await _findPaired(cancelled);
    final login = await _loginFor(peer);
    if (login == null) throw const SyncForgottenException();
    try {
      await fetchParts(
        peer,
        login,
        wanted,
        music: music,
        singer: singer,
        cancelled: cancelled,
        // The laptop's own number, so both screens say the same; 1 while
        // the parts are copied.
        progress: (making, _) => progress?.call(making),
      );
    } on SyncForgottenException {
      await _forgottenBy(peer);
      rethrow;
    } on SyncException {
      _near = null; // Maybe at another address now.
      rethrow;
    }
  }

  /// The paired laptop last found, tried first.
  SyncPeer? _near;

  /// How long to look for it.
  static const findTime = Duration(seconds: 6);

  Future<SyncPeer> _findPaired(Future<void> cancelled) async {
    final near = _near ?? state.peer;
    if (near != null && pairedWith(near) != null) {
      // Its port is another each time OffBeat starts there.
      try {
        (await Socket.connect(
          near.address,
          near.port,
          timeout: const Duration(seconds: 1),
        )).destroy();
        return _near = near;
      } on SocketException {
        _near = null;
      }
    }
    final me = await _me;
    final found = Completer<SyncPeer?>();
    final search = findSyncHosts(phone: me).listen(
      (peer) {
        if (!found.isCompleted && pairedWith(peer) != null) {
          found.complete(peer);
        }
      },
      onError: (_) {
        if (!found.isCompleted) found.complete(null);
      },
    );
    cancelled.then((_) {
      if (!found.isCompleted) found.complete(null);
    }).ignore();
    final peer = await found.future.timeout(findTime, onTimeout: () => null);
    search.cancel().ignore();
    if (peer == null) {
      throw SyncException(
        "This song's karaoke comes from ${state.paired.last.name}. Open "
        'OffBeat there, on the same Wi-Fi.',
      );
    }
    return _near = peer;
  }

  /// Syncs with [peer], which has to be paired.
  Future<void> syncWith(SyncPeer peer) async {
    final login = await _loginFor(peer);
    if (login == null) return;
    // The laptop is found. Searching on (a few hundred messages a second)
    // slowed the sync's own connection to a crawl, past its 30 s wait.
    stopSearch();
    state = state.copyWith(busy: true, message: () => null);
    try {
      final reply = await sync.syncWith(peer, login, await _export());
      final result = await ref.read(restorerProvider)(reply.data, synced: true);
      await _compare(reply.library);
      state = state.copyWith(
        peer: () => peer,
        syncedAt: () => DateTime.now(),
        message: () => _synced(result, peer.name),
      );
      _near = peer;
    } on SyncForgottenException catch (error) {
      await _forgottenBy(peer);
      _say(error.message);
    } on SyncException catch (error) {
      _say(error.message);
    } on SocketException {
      _say(
        "Couldn't reach the other device. Make sure both are on the same "
        'Wi-Fi.',
      );
    } catch (error) {
      _say(failureMessage("Couldn't sync.", error));
    }
    state = state.copyWith(busy: false);
  }

  /// Fills in which songs only one side has, and which differ.
  Future<void> _compare(List<RemoteSong> theirs) async {
    final mine = [
      for (final song in await _library())
        (
          song: song,
          size: await File(song.path).length(),
          modified: await File(song.path).lastModified(),
          audio: await cachedFingerprint(song.path),
        ),
    ];
    final result = compareLibraries(mine, theirs);
    state = state.copyWith(
      onlyThere: result.onlyThere,
      onlyHere: result.onlyHere,
      changed: result.changed,
    );
  }

  /// "2 skipped (Sign.mp3 is already there)": how many failed, and why the
  /// first one did.
  static String _skipped(int n, Object? why) =>
      '${_count(n)} skipped'
      '${why is SyncException ? ' (${why.message})' : ''}';

  /// Makes both sides the same for each of [songs]: the copy kept (the
  /// other side's with keepTheirs, else this one) replaces the other, file
  /// name and all. Then syncs again.
  Future<void> update(List<({ChangedSong song, bool keepTheirs})> songs) async {
    final peer = state.peer;
    if (peer == null || state.progress != null) return;
    final login = await _loginFor(peer);
    if (login == null) return;
    if (!await requestWriteAccess()) {
      _say('OffBeat needs access to your files first.');
      return;
    }
    var updated = 0;
    var skipped = 0;
    Object? why;
    final replacedHere = <String>[];
    for (final (i, (:song, :keepTheirs)) in songs.indexed) {
      void show(int done, int total) => state = state.copyWith(
        progress: () =>
            'Updating ${i + 1} of ${songs.length} · ${song.mine.title} '
            '${(done * 100 / total).floor()}%',
      );
      try {
        if (keepTheirs) {
          final saved = await fetchSong(
            peer,
            login,
            song.theirs,
            p.dirname(song.mine.path),
            replacing: song.mine.path,
            progress: show,
          );
          if (saved != song.mine.path) await _adopt(song.mine.path, saved);
          replacedHere.add(saved);
        } else {
          await sendSong(
            peer,
            login,
            song.mine.path,
            replaces: song.theirs,
            progress: show,
          );
        }
        updated++;
      } catch (error) {
        skipped++;
        why ??= error;
      }
    }
    state = state.copyWith(progress: () => null);
    if (replacedHere.isNotEmpty) await _reread(replacedHere);
    await syncWith(peer);
    _say(
      [
        'Updated ${_count(updated)}',
        if (skipped > 0) _skipped(skipped, why),
        ?state.message,
      ].join(' · '),
    );
  }

  static String _count(int n) => '$n ${n == 1 ? 'song' : 'songs'}';

  /// Copies [songs] from the laptop into Music/OffBeat, adds them to the
  /// library and syncs again so their favorites and playlists follow.
  Future<void> copyHere(List<RemoteSong> songs) async {
    final peer = state.peer;
    if (peer == null || state.progress != null) return;
    final login = await _loginFor(peer);
    if (login == null) return;
    if (!await requestWriteAccess()) {
      _say('OffBeat needs access to your files first.');
      return;
    }
    var copied = 0;
    var skipped = 0;
    Object? why;
    for (final (i, song) in songs.indexed) {
      try {
        await fetchSong(
          peer,
          login,
          song,
          await ref.read(inboxProvider.notifier).folder,
          progress: (done, total) => state = state.copyWith(
            progress: () =>
                'Copying ${i + 1} of ${songs.length} · ${song.title} '
                '${(done * 100 / total).floor()}%',
          ),
        );
        copied++;
      } catch (error) {
        skipped++;
        why ??= error;
      }
    }
    state = state.copyWith(progress: () => null);
    await ref
        .read(libraryProvider.notifier)
        .includeFolder(await ref.read(inboxProvider.notifier).folder);
    await syncWith(peer);
    _say(
      [
        'Copied ${_count(copied)} here',
        if (skipped > 0) _skipped(skipped, why),
        ?state.message,
      ].join(' · '),
    );
  }

  /// Sends [songs] to the laptop, which saves them in its Music/OffBeat
  /// and adds them to its library.
  Future<void> sendThere(List<Song> songs) async {
    final peer = state.peer;
    if (peer == null || state.progress != null) return;
    final login = await _loginFor(peer);
    if (login == null) return;
    var sent = 0;
    var skipped = 0;
    Object? why;
    final done = <Song>{};
    for (final (i, song) in songs.indexed) {
      try {
        await sendSong(
          peer,
          login,
          song.path,
          progress: (bytes, total) => state = state.copyWith(
            progress: () =>
                'Sending ${i + 1} of ${songs.length} · ${song.title} '
                '${(bytes * 100 / total).floor()}%',
          ),
        );
        sent++;
        done.add(song);
      } catch (error) {
        skipped++;
        why ??= error;
      }
    }
    state = state.copyWith(
      progress: () => null,
      onlyHere: [
        for (final s in state.onlyHere)
          if (!done.contains(s)) s,
      ],
      message: () => [
        'Sent ${_count(sent)} to ${peer.name}',
        if (skipped > 0) _skipped(skipped, why),
      ].join(' · '),
    );
  }

  /// What the laptop calls this phone while pairing: its model.
  static Future<String> _phoneName() async {
    try {
      final result = await Process.run('getprop', ['ro.product.model']);
      final model = (result.stdout as String).trim();
      if (model.isNotEmpty) return model;
    } catch (_) {
      // The plain name will do.
    }
    return 'Your phone';
  }
}

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../models/song.dart';
import '../services/audio_permission.dart';
import '../services/playlist_transfer.dart';
import '../services/sync.dart';
import '../services/sync.dart' as sync show syncWith;
import 'database_provider.dart';
import 'library_provider.dart';
import 'restore_provider.dart';

/// Where songs from the other device go: Music/OffBeat.
String get syncInbox => Platform.isAndroid
    ? '/storage/emulated/0/Music/OffBeat'
    : '${Platform.environment['USERPROFILE']}\\Music\\OffBeat';

/// What sync is doing, for the Sync page and the small indicators outside
/// it. Lives as long as the app, so leaving the page doesn't stop a copy
/// or close the laptop to the phone.
class SyncState {
  const SyncState({
    this.code,
    this.peers = const [],
    this.searching = false,
    this.peer,
    this.syncedAt,
    this.busy = false,
    this.message,
    this.onlyThere = const [],
    this.onlyHere = const [],
    this.progress,
  });

  /// The laptop's code while it waits for the phone; null when off.
  final String? code;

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

  /// "Copying 2 of 5 · Sign 40%" while songs move, else null.
  final String? progress;

  bool get hosting => code != null;

  SyncState copyWith({
    String? Function()? code,
    List<SyncPeer>? peers,
    bool? searching,
    SyncPeer? Function()? peer,
    DateTime? Function()? syncedAt,
    bool? busy,
    String? Function()? message,
    List<RemoteSong>? onlyThere,
    List<Song>? onlyHere,
    String? Function()? progress,
  }) => SyncState(
    code: code == null ? this.code : code(),
    peers: peers ?? this.peers,
    searching: searching ?? this.searching,
    peer: peer == null ? this.peer : peer(),
    syncedAt: syncedAt == null ? this.syncedAt : syncedAt(),
    busy: busy ?? this.busy,
    message: message == null ? this.message : message(),
    onlyThere: onlyThere ?? this.onlyThere,
    onlyHere: onlyHere ?? this.onlyHere,
    progress: progress == null ? this.progress : progress(),
  );
}

final syncProvider = NotifierProvider<SyncSession, SyncState>(SyncSession.new);

class SyncSession extends Notifier<SyncState> {
  SyncHost? _host;
  StreamSubscription<SyncPeer>? _search;
  Timer? _idle;
  Timer? _rescan;

  /// The code that last worked, so "Sync again" doesn't ask for it.
  String? _code;

  /// The laptop stops waiting after this long without a sync or copy.
  static const idleLimit = Duration(minutes: 15);

  @override
  SyncState build() {
    ref.onDispose(() {
      _host?.stop();
      _search?.cancel();
      _idle?.cancel();
      _rescan?.cancel();
    });
    return const SyncState();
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
  /// copy the shown list may not have caught up).
  Future<List<Song>> _library() async {
    final all = await ref.read(songRepositoryProvider).getAll();
    final hiddenSongs = ref.read(hiddenSongsProvider);
    final hiddenFolders = ref.read(hiddenFoldersProvider);
    return [
      for (final song in all)
        if (!hiddenSongs.contains(song.path) &&
            !hiddenFolders.contains(p.dirname(song.path)))
          song,
    ];
  }

  // The laptop side.

  /// Waits for the phone until turned off, the app closes, or nothing
  /// happens for [idleLimit].
  Future<void> startHost() async {
    if (_host != null) return;
    try {
      final host = await SyncHost.start(
        name: Platform.localHostname,
        export: _export,
        receive: (data) async {
          final result = await ref.read(restorerProvider)(data);
          _say(_synced(result, 'phone'));
        },
        library: () async => [
          for (final song in await _library())
            (path: song.path, title: song.title, artist: song.artist),
        ],
        inbox: syncInbox,
        received: (path) {
          _say('Got ${p.basename(path)} from the phone');
          // Once the songs stop coming, they join the library.
          _rescan?.cancel();
          _rescan = Timer(
            const Duration(seconds: 2),
            () => ref.read(libraryProvider.notifier).includeFolder(syncInbox),
          );
        },
        activity: _stayOn,
      );
      _host = host;
      state = state.copyWith(code: () => host.code, message: () => null);
      _stayOn();
      host.stoppedByItself.then((_) {
        _host = null;
        _idle?.cancel();
        state = state.copyWith(
          code: () => null,
          message: () =>
              'Too many wrong codes, so sync stopped. Turn it on again for '
              'a new code.',
        );
      });
    } on SocketException {
      _say(
        "Can't wait for the phone: is OffBeat already open in another "
        'window?',
      );
    }
  }

  void _stayOn() {
    _idle?.cancel();
    _idle = Timer(idleLimit, () {
      stopHost();
      _say('Sync turned off after ${idleLimit.inMinutes} quiet minutes.');
    });
  }

  Future<void> stopHost() async {
    _idle?.cancel();
    final host = _host;
    _host = null;
    state = state.copyWith(code: () => null);
    await host?.stop();
  }

  // The phone side.

  /// Looks for laptops until one has synced (or [stopSearch]).
  void startSearch() {
    if (_search != null) return;
    state = state.copyWith(searching: true, peers: const []);
    _search = findSyncHosts().listen(
      (peer) => state = state.copyWith(peers: [...state.peers, peer]),
      onError: (_) => _say("Can't search this network. Is Wi-Fi on?"),
    );
  }

  void stopSearch() {
    _search?.cancel();
    _search = null;
    state = state.copyWith(searching: false);
  }

  /// Whether [peer] can sync again without its code being typed.
  bool knowsCode(SyncPeer peer) =>
      _code != null && state.peer?.address == peer.address;

  /// Syncs with [peer]; [code] is the last one that worked when omitted.
  Future<void> syncWith(SyncPeer peer, [String? code]) async {
    code ??= _code;
    if (code == null) return;
    state = state.copyWith(busy: true, message: () => null);
    try {
      final reply = await sync.syncWith(peer, code, await _export());
      final result = await ref.read(restorerProvider)(reply.data);
      _code = code;
      await _compare(reply.library);
      stopSearch();
      state = state.copyWith(
        peer: () => peer,
        syncedAt: () => DateTime.now(),
        message: () => _synced(result, peer.name),
      );
    } on SyncException catch (error) {
      _say(error.message);
    } catch (error) {
      _say('Sync failed: $error');
    }
    state = state.copyWith(busy: false);
  }

  /// Which songs only one side has: the same song is the same file name,
  /// or the same title and artist (as a sync matches them).
  Future<void> _compare(List<RemoteSong> theirs) async {
    String byTags(String title, String artist) =>
        '${title.trim().toLowerCase()}\u0000${artist.trim().toLowerCase()}';
    final mine = await _library();
    final myFiles = {for (final s in mine) p.basename(s.path).toLowerCase()};
    final myTags = {for (final s in mine) byTags(s.title, s.artist)};
    final theirFiles = {for (final s in theirs) s.file.toLowerCase()};
    final theirTags = {for (final s in theirs) byTags(s.title, s.artist)};
    state = state.copyWith(
      onlyThere: [
        for (final s in theirs)
          if (!myFiles.contains(s.file.toLowerCase()) &&
              !myTags.contains(byTags(s.title, s.artist)))
            s,
      ],
      onlyHere: [
        for (final s in mine)
          if (!theirFiles.contains(p.basename(s.path).toLowerCase()) &&
              !theirTags.contains(byTags(s.title, s.artist)))
            s,
      ],
    );
  }

  static String _count(int n) => '$n ${n == 1 ? 'song' : 'songs'}';

  /// Copies [songs] from the laptop into Music/OffBeat, adds them to the
  /// library and syncs again so their favorites and playlists follow.
  Future<void> copyHere(List<RemoteSong> songs) async {
    final peer = state.peer, code = _code;
    if (peer == null || code == null || state.progress != null) return;
    if (!await requestWriteAccess()) {
      _say('OffBeat needs access to your files first.');
      return;
    }
    var copied = 0;
    var skipped = 0;
    for (final (i, song) in songs.indexed) {
      try {
        await fetchSong(
          peer,
          code,
          song,
          syncInbox,
          progress: (done, total) => state = state.copyWith(
            progress: () =>
                'Copying ${i + 1} of ${songs.length} · ${song.title} '
                '${(done * 100 / total).floor()}%',
          ),
        );
        copied++;
      } catch (_) {
        skipped++;
      }
    }
    state = state.copyWith(progress: () => null);
    await ref.read(libraryProvider.notifier).includeFolder(syncInbox);
    await syncWith(peer);
    _say(
      [
        'Copied ${_count(copied)} here',
        if (skipped > 0) '${_count(skipped)} skipped',
        ?state.message,
      ].join(' · '),
    );
  }

  /// Sends [songs] to the laptop, which saves them in its Music/OffBeat
  /// and adds them to its library.
  Future<void> sendThere(List<Song> songs) async {
    final peer = state.peer, code = _code;
    if (peer == null || code == null || state.progress != null) return;
    var sent = 0;
    var skipped = 0;
    final done = <Song>{};
    for (final (i, song) in songs.indexed) {
      try {
        await sendSong(
          peer,
          code,
          song.path,
          progress: (bytes, total) => state = state.copyWith(
            progress: () =>
                'Sending ${i + 1} of ${songs.length} · ${song.title} '
                '${(bytes * 100 / total).floor()}%',
          ),
        );
        sent++;
        done.add(song);
      } catch (_) {
        skipped++;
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
        if (skipped > 0) '${_count(skipped)} skipped',
      ].join(' · '),
    );
  }
}

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../core/utils/friendly_error.dart';
import '../models/song.dart';
import '../services/audio_permission.dart';
import '../services/playlist_transfer.dart';
import '../services/sync.dart';
import '../services/sync.dart' as sync show syncWith;
import 'database_provider.dart';
import 'library_provider.dart';
import 'player_provider.dart';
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
    this.changed = const [],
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

  /// Songs both sides have under the same file name, but different (edited
  /// on one side). Nothing is replaced until the user picks them.
  final List<ChangedSong> changed;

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
    List<ChangedSong>? changed,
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
    changed: changed ?? this.changed,
    progress: progress == null ? this.progress : progress(),
  );
}

/// A song both sides have, but not the same file: [theirsNewer] tells
/// which copy was changed last, and so which way an update goes.
typedef ChangedSong = ({Song mine, RemoteSong theirs, bool theirsNewer});

/// Which songs only one side has, and which both have but differ. The same
/// song is the same file name, or the same title and artist (as a sync
/// matches them); a song differs when the same file name has another size.
/// [mine] holds each song's file size and last change.
({List<RemoteSong> onlyThere, List<Song> onlyHere, List<ChangedSong> changed})
compareLibraries(
  List<({Song song, int size, DateTime modified})> mine,
  List<RemoteSong> theirs,
) {
  String byTags(String title, String artist) =>
      '${title.trim().toLowerCase()}\u0000${artist.trim().toLowerCase()}';
  final myFiles = {
    for (final m in mine) p.basename(m.song.path).toLowerCase(): m,
  };
  final myTags = {for (final m in mine) byTags(m.song.title, m.song.artist)};
  final theirFiles = {for (final s in theirs) s.file.toLowerCase()};
  final theirTags = {for (final s in theirs) byTags(s.title, s.artist)};
  return (
    onlyThere: [
      for (final s in theirs)
        if (!myFiles.containsKey(s.file.toLowerCase()) &&
            !myTags.contains(byTags(s.title, s.artist)))
          s,
    ],
    onlyHere: [
      for (final m in mine)
        if (!theirFiles.contains(p.basename(m.song.path).toLowerCase()) &&
            !theirTags.contains(byTags(m.song.title, m.song.artist)))
          m.song,
    ],
    changed: [
      for (final s in theirs)
        if (myFiles[s.file.toLowerCase()] case final m?
            when m.size != s.size && s.size > 0)
          (
            mine: m.song,
            theirs: s,
            theirsNewer: s.modified.isAfter(m.modified),
          ),
    ],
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
  Timer? _idle;
  Timer? _rescan;
  final _received = <String>{};

  /// The code that last worked, so "Sync again" doesn't ask for it.
  String? _code;

  /// The laptop stops waiting after this long without a sync or copy.
  static const idleLimit = Duration(minutes: 15);

  @override
  SyncState build() {
    ref.onDispose(() {
      _host?.stop();
      _search?.cancel();
      _searchLimit?.cancel();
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
          _received.add(path);
          // Once the songs stop coming, they join the library (and
          // replaced ones are read again).
          _rescan?.cancel();
          _rescan = Timer(const Duration(seconds: 2), () async {
            final paths = {..._received};
            _received.clear();
            await ref.read(libraryProvider.notifier).includeFolder(syncInbox);
            await _reread(paths);
          });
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

  /// Looks for laptops until one has synced, [stopSearch], or
  /// [searchLimit] passes.
  void startSearch() {
    if (_search != null) return;
    state = state.copyWith(searching: true, peers: const []);
    _search = findSyncHosts().listen(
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

  /// Brings each of [songs] up to date: the older copy is replaced by the
  /// newer one, whichever side it is on. Then syncs again.
  Future<void> update(List<ChangedSong> songs) async {
    final peer = state.peer, code = _code;
    if (peer == null || code == null || state.progress != null) return;
    if (!await requestWriteAccess()) {
      _say('OffBeat needs access to your files first.');
      return;
    }
    var updated = 0;
    var skipped = 0;
    Object? why;
    final replacedHere = <String>[];
    for (final (i, song) in songs.indexed) {
      void show(int done, int total) => state = state.copyWith(
        progress: () =>
            'Updating ${i + 1} of ${songs.length} · ${song.mine.title} '
            '${(done * 100 / total).floor()}%',
      );
      try {
        if (song.theirsNewer) {
          await fetchSong(
            peer,
            code,
            song.theirs,
            p.dirname(song.mine.path),
            replacing: song.mine.path,
            progress: show,
          );
          replacedHere.add(song.mine.path);
        } else {
          await sendSong(
            peer,
            code,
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
    final peer = state.peer, code = _code;
    if (peer == null || code == null || state.progress != null) return;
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
      } catch (error) {
        skipped++;
        why ??= error;
      }
    }
    state = state.copyWith(progress: () => null);
    await ref.read(libraryProvider.notifier).includeFolder(syncInbox);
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
    final peer = state.peer, code = _code;
    if (peer == null || code == null || state.progress != null) return;
    var sent = 0;
    var skipped = 0;
    Object? why;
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
}

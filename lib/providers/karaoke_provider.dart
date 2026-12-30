import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/utils/problem_log.dart';
import '../models/song.dart';
import '../services/karaoke.dart';
import '../services/phone_karaoke.dart';
import '../services/sync.dart' show SyncException;
import 'database_provider.dart';
import 'player_provider.dart';
import 'sync_provider.dart';

@immutable
class KaraokeState {
  const KaraokeState({
    this.on = false,
    this.vocals = 0,
    this.busy = false,
    this.progress,
    this.download,
    this.missing,
    this.problem,
    this.details,
  });

  /// Always off when the app starts: a song without its singer, with
  /// karaoke long forgotten, would look broken.
  final bool on;

  /// How much of the singer is left, 0 to 1. Saved.
  final double vocals;

  /// Making the karaoke version of the current song.
  final bool busy;

  /// How far the model is with the current song, 0 to 1; null before it
  /// starts, or when the song was done before.
  final double? progress;

  /// The phone: the laptop is done, and the song is on its way here.
  bool get copying => Platform.isAndroid && progress == 1;

  /// How far the model's download is, 0 to 1, while karaoke is first
  /// turned on; null otherwise.
  final double? download;

  /// On the phone: why the current song still plays with its singer, for
  /// under the switch; null when it doesn't.
  final String? missing;

  /// Why the last song couldn't go karaoke, for a toast.
  final String? problem;

  /// What went wrong in full, for the toast's Details.
  final String? details;

  KaraokeState copyWith({
    bool? on,
    double? vocals,
    bool? busy,
    double? Function()? progress,
    double? Function()? download,
    String? Function()? missing,
    String? Function()? problem,
    String? details,
  }) => KaraokeState(
    on: on ?? this.on,
    vocals: vocals ?? this.vocals,
    busy: busy ?? this.busy,
    progress: progress == null ? this.progress : progress(),
    download: download == null ? this.download : download(),
    missing: missing == null ? this.missing : missing(),
    problem: problem == null ? this.problem : problem(),
    details: details ?? this.details,
  );
}

/// Karaoke: the current and next song play a version with the singer taken
/// out by a model (see karaoke.dart), made on the laptop while the music
/// goes on. The phone gets its songs from the laptop it is paired with
/// (phone_karaoke.dart) and keeps them.
final karaokeProvider = NotifierProvider<KaraokeNotifier, KaraokeState>(
  KaraokeNotifier.new,
);

/// Karaoke is made with Windows' own decoders and Windows ML; the phone
/// gets it from there.
final karaokeAvailable = Platform.isWindows || Platform.isAndroid;

/// The phone's karaoke songs, shared with natural vocals.
final phoneKaraokeProvider = Provider<Future<PhoneKaraoke>>((ref) async {
  final support = (await getApplicationSupportDirectory()).path;
  final temporary = (await getTemporaryDirectory()).path;
  return PhoneKaraoke(
    cache: Directory(p.join(support, 'karaoke')),
    work: Directory(p.join(temporary, 'offbeat_karaoke')),
    getParts: ref.read(syncProvider.notifier).getParts,
    limit: ref.read(settingsRepositoryProvider).getKaraokeLimit,
  );
});

final karaokeMakerProvider = Provider<Future<KaraokeMaker>>((ref) async {
  if (Platform.isAndroid) return ref.read(phoneKaraokeProvider);
  final (files, model) = await ref.read(karaokeSetupProvider);
  return _LaptopKaraoke(files, model);
});

/// Karaoke made here, by the model.
class _LaptopKaraoke implements KaraokeMaker {
  _LaptopKaraoke(this._files, this._model);

  final KaraokeFiles _files;
  final KaraokeModel _model;

  @override
  Future<String> version(
    String path,
    double vocals, {
    void Function(double progress)? progress,
  }) => _files.make(path, vocals, model: _model.path, progress: progress);

  @override
  Future<void> keepOnly(Iterable<String> paths) => _files.keepOnly(paths);
  @override
  Future<void> release() => _files.release();
  @override
  Future<void> clear() => _files.clear();
  @override
  Future<int> cacheSize() => _files.cacheSize();
  @override
  Future<void> clearCache() => _files.clearCache();
}

/// Karaoke's files and model, shared with natural vocals (which takes the
/// singer apart to move only their voice's colour): one at a time uses
/// the model, and a song is taken apart only once.
final karaokeSetupProvider = Provider<Future<(KaraokeFiles, KaraokeModel)>>((
  ref,
) async {
  final support = (await getApplicationSupportDirectory()).path;
  return (
    KaraokeFiles(cache: Directory(p.join(support, 'karaoke'))),
    KaraokeModel(p.join(support, 'models')),
  );
});

class KaraokeNotifier extends Notifier<KaraokeState> {
  late final Future<(KaraokeFiles, KaraokeModel)> _setup = ref.read(
    karaokeSetupProvider,
  );
  late final Future<KaraokeMaker> _maker = ref.read(karaokeMakerProvider);

  /// Say it in a toast when the current song can't go karaoke: just after
  /// the user asked for it, not again at each song while the laptop is
  /// away.
  bool _tell = false;

  /// The current and next song, the ones that get karaoke versions.
  List<Song> _wanted = const [];

  /// Counts up each time the work to do changes, so older work stops.
  int _run = 0;

  /// Swaps of the player's files under way. A swap takes the playing entry
  /// out for a moment, and the queue then says the next song is playing:
  /// queue changes wait until the swaps are done.
  int _swaps = 0;

  @override
  KaraokeState build() {
    if (!karaokeAvailable) return const KaraokeState();
    _maker.then((m) => m.clear()).ignore(); // Left from an earlier run.
    ref.read(settingsRepositoryProvider).getKaraokeVocals().then((vocals) {
      if (ref.mounted) state = state.copyWith(vocals: vocals);
    });
    // Only a sign that something changed: the news can be old by the time
    // it arrives (from the middle of a swap), so the player is asked.
    ref.listen(queueProvider, (_, next) {
      // Natural vocals swaps files too.
      if (next.hasValue &&
          _swaps == 0 &&
          !ref.read(audioHandlerProvider).swappingFile) {
        _followQueue();
      }
    });
    ref.listen(fileSwapProvider, (_, _) {
      if (_swaps == 0) _followQueue();
    });
    ref.listen(failedSongProvider, (_, failed) {
      if (state.on) _log('player skipped ${failed.value?.path}');
    });
    return const KaraokeState();
  }

  /// Makes versions for a new current or next song.
  void _followQueue() {
    final handler = ref.read(audioHandlerProvider);
    final wanted = karaokeSongs(handler.songs, handler.currentIndex);
    if (listEquals(
      [for (final s in wanted) s.path],
      [for (final s in _wanted) s.path],
    )) {
      return;
    }
    _wanted = wanted;
    if (state.on) _make().ignore();
  }

  /// Runs [swap] (a change to the player's files) with queue changes held
  /// back until it is done.
  Future<void> _swap(Future<void> Function() swap) async {
    _swaps++;
    try {
      await swap();
    } finally {
      _swaps--;
    }
    if (_swaps == 0 && ref.mounted) _followQueue();
  }

  Future<void> toggle() => state.on ? _off() : _on();

  Future<void> _on() async {
    state = state.copyWith(on: true, problem: () => null);
    _tell = true;
    _log('on, vocals ${state.vocals}');
    if (Platform.isAndroid) return _make();
    final (_, model) = await _setup;
    if (!await model.ready) {
      state = state.copyWith(download: () => 0);
      try {
        await model.download(
          progress: (done) {
            if (ref.mounted) state = state.copyWith(download: () => done);
          },
        );
      } catch (error) {
        _log('model download failed: ${problemDetails(error)}');
        state = state.copyWith(
          details: 'Downloading the karaoke model: ${problemDetails(error)}',
          on: false,
          download: () => null,
          problem: () =>
              "Couldn't download the karaoke model. "
              'Check the internet and try again.',
        );
        return;
      }
      state = state.copyWith(download: () => null);
      if (!state.on) return; // Turned off while downloading.
    }
    await _make();
  }

  Future<void> _off() async {
    _run++;
    state = state.copyWith(
      on: false,
      busy: false,
      progress: () => null,
      missing: () => null,
    );
    _log('off');
    await _swap(() => ref.read(audioHandlerProvider).keepPlayedFiles(const {}));
    final files = await _maker;
    await files.keepOnly(const []);
    await files.release();
  }

  /// Asks the laptop again for the songs that aren't here (the phone).
  Future<void> retry() async {
    if (!state.on) return;
    state = state.copyWith(problem: () => null);
    _tell = true;
    await _make();
  }

  /// Saves [vocals] and, while karaoke is on, makes the versions again.
  Future<void> setVocals(double vocals) async {
    if (vocals == state.vocals) return;
    state = state.copyWith(vocals: vocals);
    await ref.read(settingsRepositoryProvider).setKaraokeVocals(vocals);
    if (state.on) await _make();
  }

  /// Makes karaoke versions of the current song, then the next, and has
  /// the player play them; the other songs go back to their own files.
  Future<void> _make() async {
    final run = ++_run;
    final files = await _maker;
    final handler = ref.read(audioHandlerProvider);
    final songs = _wanted;
    final vocals = state.vocals;
    final paths = {for (final song in songs) song.path};
    _log('run $run: ${songs.map((s) => s.title).join(' / ')}');
    await _swap(() => handler.keepPlayedFiles(paths));
    await files.keepOnly(paths); // Stops the model on a song skipped past.
    for (final (i, song) in songs.indexed) {
      if (i == 0) {
        state = state.copyWith(
          busy: true,
          progress: () => null,
          missing: () => null,
        );
      }
      try {
        final watch = Stopwatch()..start();
        var lastPct = -1;
        final file = await files.version(
          song.path,
          vocals,
          progress: i > 0
              ? null
              : (done) {
                  final pct = (done * 100).floor();
                  if (pct != lastPct && run == _run && ref.mounted) {
                    lastPct = pct;
                    state = state.copyWith(progress: () => done);
                  }
                },
        );
        _log(
          'run $run: made "${song.title}" in ${watch.elapsedMilliseconds} ms',
        );
        if (run != _run || !ref.mounted) return;
        await _swap(() => handler.setPlayedFile(song.path, file));
        _log('run $run: playing karaoke of "${song.title}"');
      } catch (error) {
        _log('run $run: failed "${song.path}": ${problemDetails(error)}');
        if (error is SyncException) {
          // The laptop is away, or doesn't have the song: it plays on.
          if (i == 0 && run == _run && ref.mounted) {
            state = state.copyWith(
              missing: () => error.message,
              problem: _tell ? () => error.message : null,
              details: 'Karaoke of "${song.path}": ${error.message}',
            );
          }
        } else if (i == 0 && run == _run) {
          state = state.copyWith(
            details:
                'Making the karaoke version of "${song.path}": '
                '${problemDetails(error)}',
            problem: () =>
                'Couldn\'t make a karaoke version of '
                '"${song.title}"',
          );
        }
      } finally {
        if (i == 0 && run == _run && ref.mounted) {
          state = state.copyWith(busy: false, progress: () => null);
          _tell = false;
        }
      }
      if (run != _run || !ref.mounted) return;
    }
    if (run == _run) {
      await files.keepOnly(paths);
      // The model holds about 2 GB while loaded (on a built-in graphics
      // chip that is ordinary memory), so it goes once both songs are made
      // and loads again, a few seconds, for the next song.
      await files.release();
    }
  }

  /// Space the music made by the model takes, in bytes.
  Future<int> cacheSize() async => (await _maker).cacheSize();

  /// Deletes the music made by the model; it is made again when needed.
  Future<void> clearCache() async => (await _maker).clearCache();

  /// How many karaoke songs are on the phone.
  Future<int> songCount() async =>
      (await ref.read(phoneKaraokeProvider)).count();

  /// The space karaoke songs may take on the phone, in bytes.
  Future<int> limit() => ref.read(settingsRepositoryProvider).getKaraokeLimit();

  /// Changes [limit]; a smaller one deletes the songs played longest ago.
  Future<void> setLimit(int bytes) async {
    await ref.read(settingsRepositoryProvider).setKaraokeLimit(bytes);
    await (await ref.read(phoneKaraokeProvider)).trim(
      keep: state.on ? ref.read(audioHandlerProvider).currentSong?.path : null,
    );
  }

  /// The model's size on disk in bytes; 0 when it isn't downloaded.
  Future<int> modelSize() async {
    final file = File((await _setup).$2.path);
    return await file.exists() ? file.length() : 0;
  }

  /// Deletes the model, with karaoke off; it downloads again when karaoke
  /// is next turned on.
  Future<void> removeModel() async {
    if (state.on) await _off();
    final file = File((await _setup).$2.path);
    if (await file.exists()) await file.delete();
    final fp16 = File('${file.path}.fp16.onnx');
    if (await fp16.exists()) await fp16.delete();
  }
}

/// The songs that get karaoke versions: the current one and the next.
List<Song> karaokeSongs(List<Song> queue, int? current) =>
    current == null || current >= queue.length
    ? const []
    : queue.sublist(current, (current + 2).clamp(0, queue.length));

/// What karaoke did, kept in errors.log too: if the app closes in the
/// middle of making a version, the last line says where.
void _log(String line) => writeLog('Karaoke: $line').ignore();

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/utils/problem_log.dart';
import '../models/song.dart';
import '../services/karaoke.dart';
import 'database_provider.dart';
import 'player_provider.dart';

@immutable
class KaraokeState {
  const KaraokeState({
    this.on = false,
    this.vocals = 0,
    this.busy = false,
    this.progress,
    this.download,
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

  /// How far the model's download is, 0 to 1, while karaoke is first
  /// turned on; null otherwise.
  final double? download;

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
    String? Function()? problem,
    String? details,
  }) => KaraokeState(
    on: on ?? this.on,
    vocals: vocals ?? this.vocals,
    busy: busy ?? this.busy,
    progress: progress == null ? this.progress : progress(),
    download: download == null ? this.download : download(),
    problem: problem == null ? this.problem : problem(),
    details: details ?? this.details,
  );
}

/// Karaoke on the laptop: the current and next song play a version with
/// the singer taken out by a model (see karaoke.dart), made while the
/// music goes on.
final karaokeProvider = NotifierProvider<KaraokeNotifier, KaraokeState>(
  KaraokeNotifier.new,
);

/// Karaoke is made with Windows' own decoders and Windows ML.
final karaokeAvailable = Platform.isWindows;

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
    _setup.then((s) => s.$1.clear()).ignore(); // Left from an earlier run.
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
    _log('on, vocals ${state.vocals}');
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
    state = state.copyWith(on: false, busy: false, progress: () => null);
    _log('off');
    await _swap(() => ref.read(audioHandlerProvider).keepPlayedFiles(const {}));
    final (files, _) = await _setup;
    await files.keepOnly(const []);
    await files.release();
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
    final (files, model) = await _setup;
    final handler = ref.read(audioHandlerProvider);
    final songs = _wanted;
    final vocals = state.vocals;
    final paths = {for (final song in songs) song.path};
    _log('run $run: ${songs.map((s) => s.title).join(' / ')}');
    await _swap(() => handler.keepPlayedFiles(paths));
    await files.keepOnly(paths); // Stops the model on a song skipped past.
    for (final (i, song) in songs.indexed) {
      if (i == 0) state = state.copyWith(busy: true, progress: () => null);
      try {
        final watch = Stopwatch()..start();
        final file = await files.make(
          song.path,
          vocals,
          model: model.path,
          progress: i > 0
              ? null
              : (done) {
                  if (run == _run && ref.mounted) {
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
        if (i == 0 && run == _run) {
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
        }
      }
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
  Future<int> cacheSize() async => (await _setup).$1.cacheSize();

  /// Deletes the music made by the model; it is made again when needed.
  Future<void> clearCache() async => (await _setup).$1.clearCache();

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

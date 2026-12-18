import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/utils/problem_log.dart';
import '../models/song.dart';
import '../services/karaoke.dart';
import '../services/natural_vocals_cache.dart';
import 'database_provider.dart';
import 'karaoke_provider.dart';
import 'player_provider.dart';

@immutable
class NaturalVocalsState {
  const NaturalVocalsState({
    this.on = true,
    this.busy = false,
    this.progress,
    this.problem,
    this.details,
  });

  /// Moving the pitch keeps the singer's own voice. Saved; on at first.
  final bool on;

  /// Making the current song's version.
  final bool busy;

  /// How far that is, 0 to 1.
  final double? progress;

  /// Why the current song couldn't get natural vocals, for a toast.
  final String? problem;

  /// What went wrong in full, for the toast's Details.
  final String? details;

  NaturalVocalsState copyWith({
    bool? on,
    bool? busy,
    double? Function()? progress,
    String? Function()? problem,
    String? details,
  }) => NaturalVocalsState(
    on: on ?? this.on,
    busy: busy ?? this.busy,
    progress: progress != null ? progress() : this.progress,
    problem: problem != null ? problem() : this.problem,
    details: details ?? this.details,
  );
}

/// Natural vocals: when the pitch moves, the song plays a version made by
/// natural_vocals_cache.dart in which the singer keeps their own voice (and
/// the formant, if set, changes the voice's colour). Until it is ready, a
/// few seconds, the song plays on with the player's ordinary pitch; then it
/// moves over at the same spot. The next song's version, when it keeps a
/// pitch or formant with Remember, is made ahead.
final naturalVocalsProvider =
    NotifierProvider<NaturalVocalsNotifier, NaturalVocalsState>(
      NaturalVocalsNotifier.new,
    );

/// Made with the app's own library (native/stretch) and the system's
/// decoders: the phone and the laptop.
final naturalVocalsAvailable = Platform.isAndroid || Platform.isWindows;

class NaturalVocalsNotifier extends Notifier<NaturalVocalsState> {
  late final Future<NaturalVocalsCache> _cache = () async {
    final cache = NaturalVocalsCache(
      cache: Directory(
        p.join((await getApplicationCacheDirectory()).path, 'natural_vocals'),
      ),
      work: Directory(
        p.join((await getTemporaryDirectory()).path, 'offbeat_natural_vocals'),
      ),
      separator: karaokeAvailable ? _KaraokeSeparator(ref) : null,
    );
    await cache.clearWork(); // Left from an earlier run.
    return cache;
  }();

  /// On or off for songs without their own choice: the last one made.
  bool _usual = true;

  /// The current song's own choice, kept with "Remember for this song".
  bool? _songOwn;

  /// The songs and settings last asked for, to tell when they change.
  List<String> _wanted = const [];

  /// The current and the next song's paths when the queue last changed.
  String? _songs;

  String _currentAndNext() {
    final handler = ref.read(audioHandlerProvider);
    final songs = handler.songs;
    final index = handler.currentIndex;
    if (index == null || index >= songs.length) return '';
    final next = index + 1 < songs.length ? songs[index + 1].path : '';
    return '${songs[index].path}\n$next';
  }

  /// Counts up each time the work changes, so older work stops.
  int _run = 0;

  /// Waits for the sliders to settle before making anything.
  Timer? _settle;

  /// Swaps of the player's files under way: as with karaoke, the queue
  /// looks wrong during one, so changes wait until they are done.
  int _swaps = 0;

  @override
  NaturalVocalsState build() {
    if (!naturalVocalsAvailable) return const NaturalVocalsState(on: false);
    // Clears what a run cut short left behind (the app killed mid-way)
    // now, not the next time natural vocals is wanted.
    _cache.ignore();
    ref.read(settingsRepositoryProvider).getNaturalVocals().then((on) {
      if (!ref.mounted) return;
      _usual = on;
      _follow();
    });
    // The queue's news comes many times a second while a song plays; only
    // a change of the current or the next song matters.
    void followQueue() {
      // Karaoke swaps files too; mid-swap the queue looks wrong.
      if (ref.read(audioHandlerProvider).swappingFile) return;
      final songs = _currentAndNext();
      if (songs == _songs) return;
      _songs = songs;
      _changed(newSong: true);
    }

    ref.listen(queueProvider, (_, next) {
      if (next.hasValue) followQueue();
    });
    ref.listen(fileSwapProvider, (_, _) => followQueue());
    ref.listen(pitchProvider, (_, _) => _changed());
    ref.listen(formantProvider, (_, _) => _changed());
    ref.onDispose(() => _settle?.cancel());
    return const NaturalVocalsState();
  }

  /// Turns it on or off: for this song only when it keeps its own sound
  /// ([forSong]), else for every song from now on.
  Future<void> setOn(bool on, {required bool forSong}) async {
    if (forSong) {
      _songOwn = on;
    } else {
      _songOwn = null;
      _usual = on;
      await ref.read(settingsRepositoryProvider).setNaturalVocals(on);
    }
    _follow();
  }

  /// A new song: its own choice, or null to use the usual one.
  void useForSong(bool? on) {
    if (!naturalVocalsAvailable) return;
    _songOwn = on;
    _follow();
  }

  void _follow() {
    final on = _songOwn ?? _usual;
    if (on == state.on) return;
    state = state.copyWith(on: on);
    _changed();
  }

  /// A new song waits only for its own sound (song_sound_provider.dart),
  /// so a version made before is heard almost from the start.
  bool _newSong = false;

  void _changed({bool newSong = false}) {
    _settle?.cancel();
    if (newSong) _newSong = true;
    _settle = Timer(Duration(milliseconds: _newSong ? 150 : 600), () {
      _newSong = false;
      if (ref.mounted && _swaps == 0) _update().ignore();
    });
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
    // Changes that came meanwhile.
    if (_swaps == 0 && ref.mounted) _changed();
  }

  /// What the current song and the next one should be, and has them made.
  Future<void> _update() async {
    final handler = ref.read(audioHandlerProvider);
    final songs = handler.songs;
    final index = handler.currentIndex;
    final settingsRepository = ref.read(settingsRepositoryProvider);
    final wanted = <(Song, VocalSettings)>[];
    if (index != null && index < songs.length) {
      wanted.add((songs[index], _settingsFor(handler.pitch, handler.formant)));
      if (index + 1 < songs.length) {
        final next = songs[index + 1];
        final kept = await settingsRepository.getSongSound(next.path);
        if (kept != null) {
          wanted.add((
            next,
            VocalSettings(
              semitones: kept.natural ? kept.pitch : 0,
              formant: kept.formant,
            ),
          ));
        }
      }
    }
    wanted.removeWhere((w) => w.$2.isNone);
    final keys = [for (final (song, s) in wanted) '${song.path}|${s.key}'];
    if (listEquals(keys, _wanted)) return;
    _wanted = keys;

    final run = ++_run;
    final cache = await _cache;
    cache.stop();
    state = state.copyWith(busy: false, progress: () => null);
    await _swap(
      () => handler.keepVocalFiles({for (final (song, _) in wanted) song.path}),
    );
    for (final (i, (song, settings)) in wanted.indexed) {
      final current = i == 0 && song.path == songs[index!].path;
      try {
        final file = await cache.make(
          song.path,
          settings,
          progress: current
              ? (done) {
                  // Only when it is made: one made before is used at once.
                  if (run == _run && ref.mounted) {
                    state = state.copyWith(busy: true, progress: () => done);
                  }
                }
              : null,
        );
        if (run != _run || !ref.mounted || file == null) return;
        await _swap(
          () => handler.setVocalFile(
            song.path,
            file,
            semitones: settings.semitones,
          ),
        );
      } catch (error) {
        logProblem(
          'Natural vocals for "${song.path}" (${settings.key})',
          error,
        ).ignore();
        if (current && run == _run && ref.mounted) {
          state = state.copyWith(
            details:
                'Natural vocals for "${song.path}": ${problemDetails(error)}',
            problem: () => "Couldn't make natural vocals for \"${song.title}\"",
          );
        }
      } finally {
        if (current && run == _run && ref.mounted) {
          state = state.copyWith(busy: false, progress: () => null);
        }
      }
    }
  }

  /// The pitch goes into the file only with natural vocals on; off, the
  /// player moves it the ordinary way.
  VocalSettings _settingsFor(double pitch, double formant) =>
      VocalSettings(semitones: state.on ? pitch : 0, formant: formant);

  /// Stops making the current song's version; it plays on with the ordinary
  /// pitch, and is made again when the pitch or formant next changes.
  Future<void> cancel() async {
    _run++;
    // Asking for the same again makes it again.
    _wanted = const [];
    (await _cache).stop();
    state = state.copyWith(busy: false, progress: () => null);
  }
}

/// Natural vocals takes the singer apart with karaoke's model, once it is
/// downloaded; the music it makes is kept with karaoke's.
class _KaraokeSeparator implements VocalSeparator {
  _KaraokeSeparator(this.ref);

  final Ref ref;

  Future<(KaraokeFiles, KaraokeModel)> get _setup =>
      ref.read(karaokeSetupProvider);

  @override
  Future<bool> get ready async => (await _setup).$2.ready;

  @override
  Future<String> music(
    String path,
    void Function(double progress) progress,
  ) async {
    final (files, model) = await _setup;
    return files.cleanMusic(path, model: model.path, progress: progress);
  }

  @override
  Future<void> cancel(String path) async => (await _setup).$1.cancel(path);

  /// The model holds about 2 GB while loaded: let it go, unless karaoke
  /// is using it.
  @override
  Future<void> done() async {
    if (ref.mounted && ref.read(karaokeProvider).on) return;
    await (await _setup).$1.release();
  }
}

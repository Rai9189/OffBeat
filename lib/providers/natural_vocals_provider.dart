import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/utils/problem_log.dart';
import '../models/song.dart';
import '../services/audio_handler.dart';
import '../services/karaoke.dart';
import '../services/natural_vocals.dart';
import '../services/natural_vocals_cache.dart';
import '../services/phone_karaoke.dart';
import 'database_provider.dart';
import 'karaoke_provider.dart';
import 'player_provider.dart';

@immutable
class NaturalVocalsState {
  const NaturalVocalsState({
    this.on = true,
    this.busy = false,
    this.improving = false,
    this.progress,
    this.problem,
    this.details,
  });

  /// Moving the pitch keeps the singer's own voice. Saved; on at first.
  final bool on;

  /// Making the current song's version.
  final bool busy;

  /// Heard already, but on the whole song: the singer is being taken apart
  /// from the music, to change alone.
  final bool improving;

  /// How far that is, 0 to 1.
  final double? progress;

  /// Why the current song couldn't get natural vocals, for a toast.
  final String? problem;

  /// What went wrong in full, for the toast's Details.
  final String? details;

  NaturalVocalsState copyWith({
    bool? on,
    bool? busy,
    bool? improving,
    double? Function()? progress,
    String? Function()? problem,
    String? details,
  }) => NaturalVocalsState(
    on: on ?? this.on,
    busy: busy ?? this.busy,
    improving: improving ?? this.improving,
    progress: progress != null ? progress() : this.progress,
    problem: problem != null ? problem() : this.problem,
    details: details ?? this.details,
  );
}

/// Natural vocals: when the pitch moves, the song plays a version made by
/// natural_vocals_cache.dart in which the singer keeps their own voice (and
/// the formant, if set, changes the voice's colour). The current song's is
/// made while it plays, from where it is on, so it is heard within about a
/// second; until then the song plays on as it was. The next song's version, when it keeps a
/// pitch or formant with Remember, is made ahead.
final naturalVocalsProvider =
    NotifierProvider<NaturalVocalsNotifier, NaturalVocalsState>(
      NaturalVocalsNotifier.new,
    );

/// Made with the app's own library (native/stretch) and the system's
/// decoders: the phone and the laptop.
final naturalVocalsAvailable = Platform.isAndroid || Platform.isWindows;

/// Where the songs' versions are made and kept.
final naturalVocalsCacheProvider = Provider<Future<NaturalVocalsCache>>((
  ref,
) async {
  final cache = NaturalVocalsCache(
    cache: Directory(
      p.join((await getApplicationCacheDirectory()).path, 'natural_vocals'),
    ),
    work: Directory(
      p.join((await getTemporaryDirectory()).path, 'offbeat_natural_vocals'),
    ),
    separator: Platform.isAndroid
        ? _PhoneSeparator(ref.read(phoneKaraokeProvider))
        : karaokeAvailable
        ? _KaraokeSeparator(ref)
        : null,
  );
  await cache.clearWork(); // Left from an earlier run.
  return cache;
});

class NaturalVocalsNotifier extends Notifier<NaturalVocalsState> {
  late final Future<NaturalVocalsCache> _cache = ref.read(
    naturalVocalsCacheProvider,
  );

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
    // Comes only once its slider is let go: no need to wait for more.
    ref.listen(
      formantProvider,
      (_, _) => _changed(settle: const Duration(milliseconds: 200)),
    );
    // Went to a spot not made yet: made again from there.
    ref.listen(leftLiveProvider, (_, next) {
      if (!next.hasValue) return;
      _dropCurrent();
      _wanted = const [];
      _changed(settle: Duration.zero);
    });
    ref.onDispose(() {
      _settle?.cancel();
      _live?.stop();
    });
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

  void _changed({
    bool newSong = false,
    Duration settle = const Duration(milliseconds: 600),
  }) {
    _settle?.cancel();
    if (newSong) _newSong = true;
    if (_newSong) settle = const Duration(milliseconds: 150);
    _settle = Timer(settle, () {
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
    if (_swaps == 0 && ref.mounted) {
      _changed(settle: const Duration(milliseconds: 200));
    }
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
    final playing = index == null || index >= songs.length
        ? null
        : songs[index].path;
    final current = wanted.where((w) => w.$1.path == playing).firstOrNull;
    final next = wanted.where((w) => w.$1.path != playing).firstOrNull;
    // A song being taken apart goes on: its music is the same whatever the
    // settings.
    cache.stop(
      keepSplit: current != null && current.$2.changesVoice ? playing : null,
    );
    // Only the next song is another: the current one is left alone.
    final key = current == null ? null : '${current.$1.path}|${current.$2.key}';
    if (key == null || key != _currentKey) {
      _currentRun++;
      _currentKey = key;
      _live?.stop();
      _live = null;
      // The same song is still being taken apart: how far that is stays.
      final goesOn =
          state.improving &&
          _improving == playing &&
          current != null &&
          current.$2.changesVoice;
      if (!goesOn && (state.busy || state.improving)) {
        state = state.copyWith(
          busy: false,
          improving: false,
          progress: () => null,
        );
      }
      await _swap(
        () =>
            handler.keepVocalFiles({for (final (song, _) in wanted) song.path}),
      );
      cache
          .clearLive(
            path: playing,
            playing: playing == null ? null : handler.vocalFileOf(playing),
          )
          .ignore();
      _making = current == null
          ? Future.value()
          : _makeCurrent(cache, current.$1, current.$2);
    }
    if (next == null) return;
    // One after the other: both at once would hold the current one up.
    await _making;
    if (run != _run || !ref.mounted) return;
    try {
      final (song, settings) = next;
      final file = await cache.make(song.path, settings);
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
        'Natural vocals for "${next.$1.path}" (${next.$2.key})',
        error,
      ).ignore();
    }
  }

  /// The current song and settings being made or made, and that work.
  String? _currentKey;

  /// Counts up with each, so work for one before it stops.
  int _currentRun = 0;

  void _dropCurrent() {
    _currentRun++;
    _currentKey = null;
  }

  Future<void> _making = Future.value();
  LiveShift? _live;

  /// The song being taken apart while it is heard.
  String? _improving;

  /// Makes the current song's version and plays it as soon as there is
  /// enough of it: first the whole song changed, if the singer has yet to be
  /// taken apart from the music, then the singer alone.
  Future<void> _makeCurrent(
    NaturalVocalsCache cache,
    Song song,
    VocalSettings settings,
  ) async {
    final handler = ref.read(audioHandlerProvider);
    final mine = _currentRun;
    bool wanted() => ref.mounted && _currentRun == mine;
    // Mostly heard within two seconds: told only when it takes longer, not
    // flashed by.
    final slow = Timer(const Duration(milliseconds: 2500), () {
      if (wanted()) state = state.copyWith(busy: true, progress: () => null);
    });
    LiveShift? live;
    try {
      final made = await cache.made(song.path, settings);
      if (!wanted()) return;
      if (made != null) {
        await _swap(
          () => handler.setVocalFile(
            song.path,
            made,
            semitones: settings.semitones,
          ),
        );
        return;
      }
      var music = !settings.changesVoice
          ? null
          : await cache.separator?.made(song.path);
      live = await _playLive(cache, song, settings, music, wanted);
      if (live == null || !wanted()) return;
      slow.cancel();
      state = state.copyWith(busy: false);

      if (music == null &&
          await cache.splits(song.path, settings) &&
          wanted()) {
        _improving = song.path;
        state = state.copyWith(improving: true);
        final liveFailure = Completer<String?>();
        live.done.then(
          (_) {},
          onError: (Object error, StackTrace stack) {
            if (!liveFailure.isCompleted) {
              if (wanted()) cache.stop();
              liveFailure.completeError(error, stack);
            }
          },
        );
        var lastPct = -1;
        try {
          music = await Future.any([
            cache.takeApart(song.path, (done) {
              final pct = (done * 100).floor();
              if (pct != lastPct && wanted() && state.improving) {
                lastPct = pct;
                state = state.copyWith(progress: () => done);
              }
            }, wanted: wanted),
            liveFailure.future,
          ]);
        } catch (_) {
          if (liveFailure.isCompleted) rethrow;
          // A mono song, the model failed, or it was stopped: the whole song
          // stays changed.
        }
        if (!wanted()) return;
        state = state.copyWith(improving: false, progress: () => null);
        if (music != null) {
          live.stop();
          live = await _playLive(cache, song, settings, music, wanted);
          if (live == null || !wanted()) return;
        }
      }

      if (!await live.done) return;
      final kept = await cache.keepLive(
        song.path,
        settings,
        live,
        split: music != null,
      );
      if (!ref.mounted) return;
      await _swap(() => handler.finishLive(song.path, live!.file, kept: kept));
    } catch (error) {
      logProblem(
        'Natural vocals for "${song.path}" (${settings.key})',
        error,
      ).ignore();
      if (!wanted()) return;
      // What there is of it would end mid-song.
      if (handler.isLive(song.path)) {
        await _swap(() => handler.setVocalFile(song.path, null));
      }
      if (!wanted()) return;
      state = state.copyWith(
        details: 'Natural vocals for "${song.path}": ${problemDetails(error)}',
        problem: () => "Couldn't make natural vocals for \"${song.title}\"",
      );
    } finally {
      slow.cancel();
      if (wanted() && (state.busy || state.improving)) {
        state = state.copyWith(
          busy: false,
          improving: false,
          progress: () => null,
        );
      }
    }
  }

  /// Starts making [song] from where it is now and plays that once enough is
  /// ready. Null when no longer [wanted].
  Future<LiveShift?> _playLive(
    NaturalVocalsCache cache,
    Song song,
    VocalSettings settings,
    String? music,
    bool Function() wanted,
  ) async {
    final handler = ref.read(audioHandlerProvider);
    await cache.source(song.path, music: music);
    if (!wanted()) return null;
    // Never only the last moments: too short to shift.
    final last = (handler.duration ?? Duration.zero) - _shortest;
    var start = handler.position - const Duration(milliseconds: 100);
    if (start > last) start = last;
    if (start < Duration.zero) start = Duration.zero;
    final live = await cache.startLive(
      song.path,
      settings,
      start: start,
      music: music,
    );
    var over = false;
    live.done.whenComplete(() => over = true).ignore();
    while (wanted() &&
        !over &&
        !live.canPlay(
          handler.position,
          ahead: OffBeatAudioHandler.liveAhead * max(1, handler.speed),
        )) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    // Throws when it failed.
    if (over) await live.done;
    if (!wanted() || handler.currentSong?.path != song.path) {
      live.stop();
      return null;
    }
    _live = live;
    await _swap(
      () => handler.setVocalFile(
        song.path,
        live.file,
        semitones: settings.semitones,
        playable: live.canPlay,
      ),
    );
    return live;
  }

  static const _shortest = Duration(seconds: 10);

  /// The voice's colour may be about to change (its slider is in sight): has
  /// the song ready to work on, which takes the phone a few seconds.
  Future<void> prepare() async {
    final song = ref.read(audioHandlerProvider).currentSong;
    if (song == null || !naturalVocalsAvailable) return;
    try {
      final cache = await _cache;
      await cache.source(
        song.path,
        music: await cache.separator?.made(song.path),
      );
    } catch (_) {
      // Told when it is really wanted.
    }
  }

  /// The pitch goes into the file only with natural vocals on; off, the
  /// player moves it the ordinary way.
  VocalSettings _settingsFor(double pitch, double formant) =>
      VocalSettings(semitones: state.on ? pitch : 0, formant: formant);

  /// Stops making the current song's version; it plays on as it does now,
  /// and is made again when the pitch or formant next changes.
  Future<void> cancel() async {
    final cache = await _cache;
    if (state.improving) {
      // Heard already: only the singer isn't taken apart.
      cache.stop();
      return;
    }
    _run++;
    // Asking for the same again makes it again.
    _wanted = const [];
    _dropCurrent();
    _live?.stop();
    cache.stop();
    state = state.copyWith(busy: false, progress: () => null);
    // The one heard until now was stopped too, for this one: it would end
    // mid-song.
    final handler = ref.read(audioHandlerProvider);
    final song = handler.currentSong;
    if (song != null && handler.isLive(song.path)) {
      await _swap(() => handler.setVocalFile(song.path, null));
    }
  }
}

/// On the phone, the songs the laptop took apart for karaoke: only for
/// those does the singer's voice change alone.
class _PhoneSeparator implements VocalSeparator {
  _PhoneSeparator(this._songs);

  final Future<PhoneKaraoke> _songs;

  @override
  Future<bool> ready(String path) async => (await _songs).has(path);

  @override
  Future<String> music(
    String path,
    void Function(double progress) progress,
  ) async => (await (await _songs).decoded(path)).music;

  @override
  Future<String?> made(String path) async {
    final songs = await _songs;
    return await songs.has(path) ? (await songs.decoded(path)).music : null;
  }

  @override
  Future<String?> song(String path) async {
    final songs = await _songs;
    return await songs.has(path) ? (await songs.decoded(path)).song : null;
  }

  @override
  Future<void> cancel(String path) async {}

  @override
  Future<void> done() async {}
}

/// Natural vocals takes the singer apart with karaoke's model, once it is
/// downloaded; the music it makes is kept with karaoke's.
class _KaraokeSeparator implements VocalSeparator {
  _KaraokeSeparator(this.ref);

  final Ref ref;

  Future<(KaraokeFiles, KaraokeModel)> get _setup =>
      ref.read(karaokeSetupProvider);

  @override
  Future<bool> ready(String path) async => (await _setup).$2.ready;

  @override
  Future<String?> song(String path) async => null;

  @override
  Future<String> music(
    String path,
    void Function(double progress) progress,
  ) async {
    final (files, model) = await _setup;
    final sourceWav = await (await ref.read(
      naturalVocalsCacheProvider,
    )).readySource(path);
    return files.cleanMusic(
      path,
      model: model.path,
      sourceWav: sourceWav,
      progress: progress,
    );
  }

  @override
  Future<String?> made(String path) async =>
      (await _setup).$1.cleanMusicMade(path);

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

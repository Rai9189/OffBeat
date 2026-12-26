// ignore_for_file: depend_on_referenced_packages
import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio_platform_interface/just_audio_platform_interface.dart';
import 'package:offbeat/models/song.dart';
import 'package:offbeat/providers/database_provider.dart';
import 'package:offbeat/providers/natural_vocals_provider.dart';
import 'package:offbeat/providers/player_provider.dart';
import 'package:offbeat/services/audio_handler.dart';
import 'package:offbeat/services/natural_vocals.dart';
import 'package:offbeat/services/natural_vocals_cache.dart';
import 'package:offbeat/services/storage/database.dart';
import 'package:path/path.dart' as p;

const _length = Duration(minutes: 4);

class _Platform extends JustAudioPlatform {
  @override
  Future<AudioPlayerPlatform> init(InitRequest request) async =>
      _Player(request.id);
  @override
  Future<DisposePlayerResponse> disposePlayer(DisposePlayerRequest r) async =>
      DisposePlayerResponse();
  @override
  Future<DisposeAllPlayersResponse> disposeAllPlayers(
    DisposeAllPlayersRequest r,
  ) async => DisposeAllPlayersResponse();
}

/// A paused player that is where it was last told to be.
class _Player extends AudioPlayerPlatform {
  _Player(super.id);

  final _events = StreamController<PlaybackEventMessage>.broadcast();
  int _index = 0;

  void _tell(int index, Duration position) => _events.add(
    PlaybackEventMessage(
      processingState: ProcessingStateMessage.ready,
      updateTime: DateTime.now(),
      updatePosition: position,
      bufferedPosition: _length,
      duration: _length,
      icyMetadata: null,
      currentIndex: _index = index,
      androidAudioSessionId: null,
    ),
  );

  @override
  Stream<PlaybackEventMessage> get playbackEventMessageStream => _events.stream;
  @override
  Future<LoadResponse> load(LoadRequest r) async {
    _tell(r.initialIndex ?? 0, r.initialPosition ?? Duration.zero);
    return LoadResponse(duration: _length);
  }

  @override
  Future<SeekResponse> seek(SeekRequest r) async {
    _tell(r.index ?? _index, r.position ?? Duration.zero);
    return SeekResponse();
  }

  @override
  Future<PlayResponse> play(PlayRequest r) async => PlayResponse();
  @override
  Future<PauseResponse> pause(PauseRequest r) async => PauseResponse();
  @override
  Future<SetVolumeResponse> setVolume(SetVolumeRequest r) async =>
      SetVolumeResponse();
  @override
  Future<SetSpeedResponse> setSpeed(SetSpeedRequest r) async =>
      SetSpeedResponse();
  @override
  Future<SetPitchResponse> setPitch(SetPitchRequest r) async =>
      SetPitchResponse();
  @override
  Future<SetLoopModeResponse> setLoopMode(SetLoopModeRequest r) async =>
      SetLoopModeResponse();
  @override
  Future<SetShuffleModeResponse> setShuffleMode(
    SetShuffleModeRequest r,
  ) async => SetShuffleModeResponse();
  @override
  Future<SetShuffleOrderResponse> setShuffleOrder(
    SetShuffleOrderRequest r,
  ) async => SetShuffleOrderResponse();
  @override
  Future<SetSkipSilenceResponse> setSkipSilence(
    SetSkipSilenceRequest r,
  ) async => SetSkipSilenceResponse();
  @override
  Future<SetAndroidAudioAttributesResponse> setAndroidAudioAttributes(
    SetAndroidAudioAttributesRequest r,
  ) async => SetAndroidAudioAttributesResponse();
  @override
  Future<ConcatenatingInsertAllResponse> concatenatingInsertAll(
    ConcatenatingInsertAllRequest r,
  ) async => ConcatenatingInsertAllResponse();
  @override
  Future<ConcatenatingRemoveRangeResponse> concatenatingRemoveRange(
    ConcatenatingRemoveRangeRequest r,
  ) async => ConcatenatingRemoveRangeResponse();
  @override
  Future<ConcatenatingMoveResponse> concatenatingMove(
    ConcatenatingMoveRequest r,
  ) async => ConcatenatingMoveResponse();
}

class _Codec extends AudioCodec {
  final decoded = <String>[];
  @override
  Future<void> toWav(String from, String to) async {
    decoded.add(from);
    await File(to).writeAsString('wav');
  }

  @override
  Future<void> toM4a(String from, String to) async =>
      File(to).writeAsStringSync('m4a');
}

/// The model: takes the song apart once [end] is told.
class _Separator implements VocalSeparator {
  final end = Completer<void>();
  void Function(double)? progress;
  int calls = 0;
  bool cancelled = false;

  @override
  Future<bool> ready(String path) async => true;
  @override
  Future<String?> song(String path) async => null;
  @override
  Future<String?> made(String path) async => null;
  @override
  Future<String> music(String path, void Function(double) progress) async {
    calls++;
    this.progress = progress;
    await end.future;
    return 'music.wav';
  }

  @override
  Future<void> cancel(String path) async => cancelled = true;
  @override
  Future<void> done() async {}
}

/// Has a minute from its start ready at once, and the rest on [finish].
class _Live implements LiveShift {
  _Live(this._of);
  final LiveShift _of;
  final _done = Completer<bool>();
  bool stopped = false;

  void finish() => _done.complete(true);

  @override
  bool get finished => _done.isCompleted && !stopped;
  @override
  bool canPlay(Duration position, {Duration ahead = Duration.zero}) =>
      finished ||
      (position >= start &&
          position + ahead <= start + const Duration(minutes: 1));
  @override
  late final Future<bool> done = _done.future;
  @override
  void stop() {
    stopped = true;
    if (!_done.isCompleted) _done.complete(false);
  }

  @override
  int voicePitch = 0;
  @override
  String get file => _of.file;
  @override
  Duration get start => _of.start;
  @override
  double get formant => _of.formant;
  @override
  String? get music => _of.music;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _until(bool Function() done) async {
  final end = DateTime.now().add(const Duration(seconds: 10));
  while (!done()) {
    if (DateTime.now().isAfter(end)) fail('Waited too long');
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  binding.defaultBinaryMessenger.setMockMethodCallHandler(
    const MethodChannel('com.ryanheise.audio_session'),
    (_) async => null,
  );
  JustAudioPlatform.instance = _Platform();

  late Directory dir;
  late Song song;
  late OffBeatAudioHandler handler;
  late _Separator separator;
  late _Codec codec;
  late List<_Live> lives;
  late ProviderContainer container;
  late List<NaturalVocalsState> states;

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('natural_vocals_provider_');
    song = Song.fromPath(p.join(dir.path, 'a.mp3'));
    File(song.path).writeAsStringSync('song');
    separator = _Separator();
    codec = _Codec();
    lives = [];
    handler = OffBeatAudioHandler();
    final database = AppDatabase(NativeDatabase.memory());
    container = ProviderContainer(
      overrides: [
        audioHandlerProvider.overrideWithValue(handler),
        databaseProvider.overrideWithValue(database),
        naturalVocalsCacheProvider.overrideWithValue(
          Future.value(
            NaturalVocalsCache(
              cache: Directory(p.join(dir.path, 'cache')),
              work: Directory(p.join(dir.path, 'work')),
              codec: codec,
              separator: separator,
              live: (shift) {
                final live = _Live(shift);
                lives.add(live);
                return live;
              },
            ),
          ),
        ),
      ],
    );
    states = [];
    container.listen(naturalVocalsProvider, (_, next) => states.add(next));
    await handler.loadQueue([song], 0);
    await handler.seek(const Duration(minutes: 1));
    await _until(() => handler.position == const Duration(minutes: 1));
    addTearDown(() async {
      container.dispose();
      await handler.dispose();
      await database.close();
      dir.deleteSync(recursive: true);
    });
  });

  String? plays() => handler.vocalFileOf(song.path);

  test('another colour while the singer is being found', () async {
    await handler.setFormant(4);
    // Heard at once, the whole song changed, from where it is.
    await _until(() => plays() != null);
    expect(lives.single.formant, 4);
    expect(lives.single.music, isNull);
    expect(lives.single.start, const Duration(milliseconds: 59900));
    await _until(() => separator.progress != null);
    separator.progress!(0.45);
    expect(container.read(naturalVocalsProvider).improving, isTrue);
    states.clear();

    await handler.setFormant(-2);
    await _until(() => lives.length == 2 && plays() == lives[1].file);
    expect(lives[1].formant, -2);
    expect(lives[0].stopped, isTrue);
    // The bar never went back.
    await _until(() => separator.progress != null);
    separator.progress!(0.5);
    expect(states.map((s) => s.progress), everyElement(greaterThan(0.44)));
    expect(states.map((s) => s.improving), everyElement(isTrue));
    expect(separator.calls, 1);
    expect(separator.cancelled, isFalse);
    expect(codec.decoded, hasLength(1));

    // Found: now only the singer changes.
    separator.end.complete();
    await _until(() => lives.length == 3 && plays() == lives[2].file);
    expect(lives[2].music, 'music.wav');
    expect(lives[2].formant, -2);
    expect(container.read(naturalVocalsProvider).improving, isFalse);

    // Whole: kept for the next time.
    lives[2].finish();
    await _until(() => plays()!.endsWith('c.m4a'));
    expect(File(plays()!).existsSync(), isTrue);
    expect(states.map((s) => s.problem), everyElement(isNull));
  });

  test('to a spot not made yet: made again from there', () async {
    await handler.setPitch(3);
    await _until(() => plays() != null);
    expect(lives.single.start, const Duration(milliseconds: 59900));

    // Within what is made: nothing changes.
    await handler.seek(const Duration(seconds: 90));
    expect(plays(), lives.single.file);

    await handler.seek(const Duration(minutes: 3));
    await _until(() => lives.length == 2 && plays() == lives[1].file);
    expect(lives[1].start, const Duration(milliseconds: 179900));
    expect(handler.position, const Duration(minutes: 3));
  });

  test('back to normal: the song itself again', () async {
    await handler.setPitch(3);
    await _until(() => plays() != null);
    await handler.setPitch(0);
    await _until(() => plays() == null);
    expect(lives.single.stopped, isTrue);
  });

  test('failing half-way: the song itself, not half of it', () async {
    await handler.setPitch(3);
    await _until(() => plays() != null);
    lives.single._done.completeError(const VocalShiftException('disk full'));
    await _until(() => container.read(naturalVocalsProvider).problem != null);
    expect(plays(), isNull);
  });
}

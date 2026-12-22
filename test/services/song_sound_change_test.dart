// ignore_for_file: depend_on_referenced_packages
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio_platform_interface/just_audio_platform_interface.dart';
import 'package:offbeat/models/song.dart';
import 'package:offbeat/services/audio_handler.dart';

/// A player that only writes down what it is told, in order.
class _Platform extends JustAudioPlatform {
  _Player? player;

  @override
  Future<AudioPlayerPlatform> init(InitRequest request) async =>
      player = _Player(request.id);

  @override
  Future<DisposePlayerResponse> disposePlayer(DisposePlayerRequest r) async =>
      DisposePlayerResponse();

  @override
  Future<DisposeAllPlayersResponse> disposeAllPlayers(
    DisposeAllPlayersRequest r,
  ) async => DisposeAllPlayersResponse();
}

class _Player extends AudioPlayerPlatform {
  _Player(super.id);

  static const length = Duration(milliseconds: 600);

  final log = <String>[];
  final _events = StreamController<PlaybackEventMessage>.broadcast();
  int index = 0;

  void tell(int at, [Duration position = Duration.zero]) {
    index = at;
    _events.add(
      PlaybackEventMessage(
        processingState: ProcessingStateMessage.ready,
        updateTime: DateTime.now(),
        updatePosition: position,
        bufferedPosition: length,
        duration: length,
        icyMetadata: null,
        currentIndex: at,
        androidAudioSessionId: null,
      ),
    );
  }

  @override
  Stream<PlaybackEventMessage> get playbackEventMessageStream => _events.stream;

  @override
  Future<LoadResponse> load(LoadRequest request) async {
    log.add('load');
    tell(request.initialIndex ?? 0);
    return LoadResponse(duration: length);
  }

  @override
  Future<PlayResponse> play(PlayRequest request) async => PlayResponse();
  @override
  Future<PauseResponse> pause(PauseRequest request) async => PauseResponse();
  @override
  Future<SetVolumeResponse> setVolume(SetVolumeRequest request) async {
    log.add('volume ${request.volume}');
    return SetVolumeResponse();
  }

  @override
  Future<SetSpeedResponse> setSpeed(SetSpeedRequest request) async {
    log.add('speed ${request.speed}');
    return SetSpeedResponse();
  }

  @override
  Future<SetPitchResponse> setPitch(SetPitchRequest request) async {
    log.add('pitch ${request.pitch}');
    return SetPitchResponse();
  }

  @override
  Future<SeekResponse> seek(SeekRequest request) async {
    log.add('seek ${request.index}');
    tell(request.index ?? index, request.position ?? Duration.zero);
    return SeekResponse();
  }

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
}

/// A song's own speed and pitch are set in a short silence before it
/// starts, never while it already plays.
void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  binding.defaultBinaryMessenger.setMockMethodCallHandler(
    const MethodChannel('com.ryanheise.audio_session'),
    (_) async => null,
  );
  final platform = _Platform();
  JustAudioPlatform.instance = platform;

  final songs = [for (final n in 'abc'.split('')) Song.fromPath('/$n.mp3')];
  // b is remembered an octave up and faster; a and c play as usual.
  late OffBeatAudioHandler handler;
  Future<_Player> start(int index, {bool endsEarly = true}) async {
    handler = OffBeatAudioHandler(endsEarly: endsEarly)
      ..soundFor = (path) =>
          path == '/b.mp3' ? (speed: 1.5, pitch: 12) : (speed: 1, pitch: 0);
    await handler.loadQueue(songs, index);
    unawaited(handler.play());
    await pumpEventQueue();
    return platform.player!..log.clear();
  }

  const toB = ['volume 0.0', 'speed 1.5', 'pitch 2.0', 'seek 1', 'volume 1.0'];

  test('Next: silence, the new sound, then the song', () async {
    final player = await start(0);
    await handler.skipToNext();
    await pumpEventQueue();
    expect(player.log, toB);
    expect(handler.speed, 1.5);
    expect(handler.pitch, 12);
    await handler.dispose();
  });

  test('a song ending moves on just before its end, the same way', () async {
    final player = await start(0);
    await Future<void>.delayed(_Player.length);
    expect(player.log, toB);
    expect(handler.currentSong, songs[1]);
    await handler.dispose();
  });

  test('laptop: the same for Next, but a song plays to its end', () async {
    final player = await start(0, endsEarly: false);
    await Future<void>.delayed(_Player.length);
    expect(player.log, isEmpty);
    await handler.skipToNext();
    await pumpEventQueue();
    expect(player.log, toB);
    await handler.dispose();
  });

  test('songs that sound the same are left to the player', () async {
    final player = await start(0);
    handler.soundFor = (_) => (speed: 1, pitch: 0);
    await handler.skipToNext();
    await Future<void>.delayed(_Player.length);
    expect(player.log, ['seek 1']);
    await handler.dispose();
  });

  test('got to the song before that: it starts over in its sound', () async {
    final player = await start(0);
    player.tell(1);
    await pumpEventQueue();
    expect(player.log.first, 'volume 0.0');
    expect(player.log, containsAllInOrder(['pitch 2.0', 'seek null']));
    expect(player.log.last, 'volume 1.0');
    await handler.dispose();
  });

  test('the sleep timer still stops at the end of the song', () async {
    await start(0);
    var stopped = false;
    handler.stopAtSongEnd(() => stopped = true);
    await Future<void>.delayed(_Player.length);
    expect(stopped, isTrue);
    expect(handler.playing, isFalse);
    await handler.dispose();
  });
}

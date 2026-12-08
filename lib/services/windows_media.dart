import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/player_provider.dart';

const _channel = MethodChannel('offbeat/media');

/// Windows' media controls (windows/runner/media_controls.cpp): the media
/// keys work while another window is in front, and the panel by the volume
/// shows the song and its cover. Watched by HomeScreen, like the Android
/// home widget.
final windowsMediaProvider = Provider<void>((ref) {
  if (!Platform.isWindows) return;
  final handler = ref.watch(audioHandlerProvider);
  _channel.setMethodCallHandler((call) async {
    switch (call.arguments) {
      case 'play':
        await handler.play();
      case 'pause':
        await handler.pause();
      case 'next':
        await handler.skipToNext();
      case 'previous':
        await handler.skipToPrevious();
    }
  });
  ref.onDispose(() => _channel.setMethodCallHandler(null));

  final song = ref.watch(currentSongProvider).value;
  final playing = ref.watch(
    playerStateProvider.select((state) => state.value?.playing ?? false),
  );
  _channel
      .invokeMethod<void>('update', {
        'title': song?.title,
        'artist': song?.artist,
        'album': song?.album,
        'cover': song?.coverPath,
        'playing': playing,
      })
      // Media controls that miss one update are not worth a crash.
      .catchError((Object _) {});
});

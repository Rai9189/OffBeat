import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/player_provider.dart';

const _channel = MethodChannel('offbeat/widget');

/// Keeps the Android home screen widget showing the current song and
/// whether it plays. Watched by HomeScreen, like the other player helpers.
final homeWidgetProvider = Provider<void>((ref) {
  if (!Platform.isAndroid) return;
  final song = ref.watch(currentSongProvider).value;
  final playing = ref.watch(
    playerStateProvider.select((state) => state.value?.playing ?? false),
  );
  _channel
      .invokeMethod<void>('update', {
        'title': song?.title,
        'artist': song?.artist,
        // Online covers are web addresses; the widget only reads files.
        'cover': song?.coverPath?.startsWith('http') ?? true
            ? null
            : song?.coverPath,
        'playing': playing,
      })
      // A widget that misses one update is not worth a crash.
      .catchError((Object _) {});
});

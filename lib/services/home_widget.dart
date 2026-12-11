import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme.dart';
import '../providers/player_provider.dart';
import '../providers/theme_provider.dart';

const _channel = MethodChannel('offbeat/widget');

/// Keeps the Android home screen widget showing the current song and
/// whether it plays. Watched by HomeScreen, like the other player helpers.
final homeWidgetProvider = Provider<void>((ref) {
  if (!Platform.isAndroid) return;
  final song = ref.watch(currentSongProvider).value;
  final playing = ref.watch(
    playerStateProvider.select((state) => state.value?.playing ?? false),
  );
  final accent = widgetAccent(
    ref.watch(coverAccentProvider).value ??
        ref.watch(appearanceProvider.select((look) => look.accent)),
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
        'accent': accent.color.toARGB32(),
        'onAccent': accent.onColor.toARGB32(),
      })
      // A widget that misses one update is not worth a crash.
      .catchError((Object _) {});
});

/// The play circle's color on the widget, which is always dark: the accent
/// as dark mode shows it, made readable on the widget's panel, and the icon
/// color that reads on it.
({Color color, Color onColor}) widgetAccent(Color accent) {
  final color = AppTheme.readableOn(accent, OffBeatColors.surface);
  return (
    color: color,
    onColor:
        AppTheme.contrast(OffBeatColors.ink, color) >=
            AppTheme.contrast(Colors.white, color)
        ? OffBeatColors.ink
        : Colors.white,
  );
}

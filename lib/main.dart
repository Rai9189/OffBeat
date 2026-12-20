import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio_media_kit/just_audio_media_kit.dart';

import 'app.dart';
import 'core/theme.dart';
import 'providers/player_provider.dart';
import 'services/audio_handler.dart';
import 'services/audio_permission.dart';
import 'services/mpv_equalizer.dart';
import 'services/mpv_tracks.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // The bundled font's license, shown under Settings → About → Licenses.
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks([
      'Plus Jakarta Sans',
    ], await rootBundle.loadString('assets/fonts/OFL.txt'));
    // Natural vocals' pitch shifting (native/stretch).
    yield LicenseEntryWithLineBreaks([
      'Signalsmith Stretch',
    ], await rootBundle.loadString('assets/licenses/signalsmith.txt'));
  });

  // just_audio has no Windows support of its own; media_kit provides it.
  // Android keeps using just_audio's built-in player.
  JustAudioMediaKit.ensureInitialized(linux: false, windows: true);
  // The laptop's equalizer goes on each player media_kit makes.
  JustAudioMediaKit.onPlayerCreated = (player) {
    mpvEqualizer.attach(player);
    rememberMpvPlayer(player);
  };

  // Tell the OS we play music. just_audio then pauses automatically for
  // phone calls and when headphones are unplugged, and resumes after a call.
  final session = await AudioSession.instance;
  await session.configure(const AudioSessionConfiguration.music());

  final audioHandler = await _initAudioHandler();

  runApp(
    ProviderScope(
      overrides: [audioHandlerProvider.overrideWithValue(audioHandler)],
      child: const OffBeatApp(),
    ),
  );
}

/// On Android the handler runs inside audio_service, which keeps music
/// playing in the background and shows the media notification. audio_service
/// has no Windows support, so there the handler is used directly.
Future<OffBeatAudioHandler> _initAudioHandler() async {
  if (!Platform.isAndroid) return OffBeatAudioHandler();

  final handler = await AudioService.init(
    builder: OffBeatAudioHandler.new,
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'com.rai9189.offbeat.playback',
      androidNotificationChannelName: 'Playback',
      androidNotificationChannelDescription: 'Music controls',
      notificationColor: OffBeatColors.accent,
      androidNotificationIcon: 'drawable/ic_stat_offbeat',
      // Keep the service in the foreground while paused, so resuming from
      // the notification or a headset never hits Android's background
      // start limits.
      androidStopForegroundOnPause: false,
    ),
  );
  // The media panel's close button quits the app altogether.
  return handler..onClose = quitApp;
}

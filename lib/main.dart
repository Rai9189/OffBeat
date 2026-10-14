import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio_media_kit/just_audio_media_kit.dart';

import 'app.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  // just_audio has no Windows support of its own; media_kit provides it.
  // Android keeps using just_audio's built-in player.
  JustAudioMediaKit.ensureInitialized(linux: false, windows: true);

  // Later: initialize audio_service (week 5) and the database (week 6) here.
  runApp(const ProviderScope(child: OffBeatApp()));
}

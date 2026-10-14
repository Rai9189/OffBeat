import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';

void main() {
  // Later: initialize audio_service (week 5) and the database (week 6) here.
  runApp(const ProviderScope(child: OffBeatApp()));
}

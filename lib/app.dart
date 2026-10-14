import 'package:flutter/material.dart';

import 'core/theme.dart';
import 'screens/library_screen.dart';

class OffBeatApp extends StatelessWidget {
  const OffBeatApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'OffBeat',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.dark(),
      home: const LibraryScreen(),
    );
  }
}

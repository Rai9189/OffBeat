import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/theme.dart';
import 'providers/theme_provider.dart';
import 'screens/home_screen.dart';
import 'widgets/player_shortcuts.dart';

class OffBeatApp extends ConsumerWidget {
  const OffBeatApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp(
      title: 'OffBeat',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: ref.watch(themeModeProvider),
      home: const HomeScreen(),
      builder: (context, child) => PlayerShortcuts(child: child!),
    );
  }
}

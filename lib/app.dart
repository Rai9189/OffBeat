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
    final look = ref.watch(appearanceProvider);
    // While a new cover loads, value keeps the previous cover's color.
    final accent = ref.watch(coverAccentProvider).value ?? look.accent;
    ThemeData theme(Brightness brightness) =>
        AppTheme.build(skin: look.skin, brightness: brightness, accent: accent);

    return MaterialApp(
      title: 'OffBeat',
      debugShowCheckedModeBanner: false,
      theme: theme(Brightness.light),
      darkTheme: theme(Brightness.dark),
      themeMode: switch (look.skin.brightness) {
        null => look.mode,
        Brightness.dark => ThemeMode.dark,
        Brightness.light => ThemeMode.light,
      },
      home: const HomeScreen(),
      builder: (context, child) => PlayerShortcuts(child: child!),
    );
  }
}

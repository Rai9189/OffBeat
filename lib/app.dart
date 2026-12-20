import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/theme.dart';
import 'providers/theme_provider.dart';
import 'screens/home_screen.dart';
import 'widgets/app_backdrop.dart';
import 'widgets/background_work.dart';
import 'widgets/player_shortcuts.dart';

class OffBeatApp extends ConsumerWidget {
  const OffBeatApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = ref.watch(appearanceProvider);
    // While a new cover loads, value keeps the previous cover's color.
    final accent = ref.watch(coverAccentProvider).value ?? look.accent;
    ThemeData theme(Brightness brightness) => AppTheme.build(
      skin: look.skin,
      brightness: brightness,
      accent: accent,
      seeThrough: look.backdrop.isPicture,
    );

    final reduceMotion = ref.watch(reduceMotionProvider);
    return MaterialApp(
      title: 'OffBeat',
      navigatorKey: rootNavigatorKey,
      debugShowCheckedModeBanner: false,
      theme: theme(Brightness.light),
      darkTheme: theme(Brightness.dark),
      themeMode: look.themeMode,
      home: const HomeScreen(),
      // The chosen picture sits under every page, which then lets it show.
      builder: (context, child) {
        final page = Stack(
          fit: StackFit.expand,
          children: [
            if (look.backdrop.isPicture) const AppBackdrop(),
            BackgroundWork(child: PlayerShortcuts(child: child!)),
          ],
        );
        // The app's own "Reduce animations", read everywhere the system's
        // setting is.
        return reduceMotion
            ? MediaQuery(
                data: MediaQuery.of(context).copyWith(disableAnimations: true),
                child: page,
              )
            : page;
      },
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/library_provider.dart';
import '../providers/playback_memory_provider.dart';
import '../providers/player_provider.dart';
import '../widgets/mini_player.dart';
import 'favorites_screen.dart';
import 'library_screen.dart';
import 'now_playing_screen.dart';
import 'playlists_screen.dart';
import 'settings_screen.dart';

/// App shell: the tabs, the mini player and the bottom navigation.
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  int _tab = 0;

  static const _tabs = [
    (
      icon: Icons.library_music_outlined,
      selectedIcon: Icons.library_music,
      label: 'Library',
      screen: LibraryScreen(),
    ),
    (
      icon: Icons.favorite_border,
      selectedIcon: Icons.favorite,
      label: 'Favorites',
      screen: FavoritesScreen(),
    ),
    (
      icon: Icons.queue_music_outlined,
      selectedIcon: Icons.queue_music,
      label: 'Playlists',
      screen: PlaylistsScreen(),
    ),
    (
      icon: Icons.settings_outlined,
      selectedIcon: Icons.settings,
      label: 'Settings',
      screen: SettingsScreen(),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    ref.watch(playbackMemoryProvider);
    _listenForMessages();

    return Scaffold(
      body: IndexedStack(
        index: _tab,
        children: [for (final tab in _tabs) tab.screen],
      ),
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          MiniPlayer(
            onTap: () => Navigator.of(context).push(NowPlayingScreen.route()),
          ),
          NavigationBar(
            selectedIndex: _tab,
            onDestinationSelected: (index) => setState(() => _tab = index),
            destinations: [
              for (final tab in _tabs)
                NavigationDestination(
                  icon: Icon(tab.icon),
                  selectedIcon: Icon(tab.selectedIcon),
                  label: tab.label,
                ),
            ],
          ),
        ],
      ),
    );
  }

  /// Shows scan results and playback problems as snackbars, whichever tab
  /// is open.
  void _listenForMessages() {
    ref.listen(libraryProvider.select((s) => s.message), (_, message) {
      if (message != null) _showSnackBar(message);
    });
    ref.listen(failedSongProvider, (_, failed) {
      final song = failed.value;
      if (song != null) {
        _showSnackBar("Skipped \"${song.title}\": can't play this file");
      }
    });
  }

  void _showSnackBar(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
}

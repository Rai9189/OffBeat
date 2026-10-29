import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../providers/library_provider.dart';
import '../providers/play_count_provider.dart';
import '../providers/playback_memory_provider.dart';
import '../providers/player_provider.dart';
import '../providers/sound_provider.dart';
import '../services/audio_permission.dart';
import '../widgets/mini_player.dart';
import '../widgets/now_playing_view.dart';
import 'favorites_screen.dart';
import 'library_screen.dart';
import 'now_playing_screen.dart';
import 'playlists_screen.dart';
import 'settings_screen.dart';

/// Windows wider than this get the laptop layout.
const wideLayoutWidth = 800.0;

/// App shell: the tabs plus navigation and player. Phones get a bottom bar
/// and mini player; wide windows a sidebar and a Now Playing panel.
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
      selectedIcon: Icons.library_music_rounded,
      label: 'Library',
      screen: LibraryScreen(),
    ),
    (
      icon: Icons.favorite_border_rounded,
      selectedIcon: Icons.favorite_rounded,
      label: 'Favorites',
      screen: FavoritesScreen(),
    ),
    (
      icon: Icons.queue_music_outlined,
      selectedIcon: Icons.queue_music_rounded,
      label: 'Playlists',
      screen: PlaylistsScreen(),
    ),
    (
      icon: Icons.settings_outlined,
      selectedIcon: Icons.settings_rounded,
      label: 'Settings',
      screen: SettingsScreen(),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    ref.watch(playbackMemoryProvider);
    ref.watch(playCountProvider);
    ref.watch(soundEffectsProvider);
    _listenForMessages();
    // Ctrl+F jumps to the library, which then opens its search field.
    ref.listen(searchRequestProvider, (_, _) => _selectTab(0));

    final tabs = _TabFade(
      index: _tab,
      child: IndexedStack(
        index: _tab,
        children: [for (final tab in _tabs) tab.screen],
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) => constraints.maxWidth > wideLayoutWidth
          ? _buildWide(tabs, extendedRail: constraints.maxWidth > 1100)
          : _buildNarrow(tabs),
    );
  }

  /// Phones: tabs, mini player and bottom navigation.
  Widget _buildNarrow(Widget tabs) {
    return Scaffold(
      body: tabs,
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // The navigation bar below already keeps clear of the system bar.
          MediaQuery.removePadding(
            context: context,
            removeBottom: true,
            child: MiniPlayer(
              onTap: () => Navigator.of(context).push(NowPlayingScreen.route()),
            ),
          ),
          NavigationBar(
            selectedIndex: _tab,
            onDestinationSelected: _selectTab,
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

  /// Laptops and wide windows: sidebar, list, and Now Playing on the right.
  Widget _buildWide(Widget tabs, {required bool extendedRail}) {
    return Scaffold(
      body: Row(
        children: [
          NavigationRail(
            extended: extendedRail,
            selectedIndex: _tab,
            onDestinationSelected: _selectTab,
            labelType: extendedRail
                ? NavigationRailLabelType.none
                : NavigationRailLabelType.all,
            leading: Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: SvgPicture.asset(
                'assets/logo/offbeat.svg',
                width: 40,
                height: 40,
              ),
            ),
            destinations: [
              for (final tab in _tabs)
                NavigationRailDestination(
                  icon: Icon(tab.icon),
                  selectedIcon: Icon(tab.selectedIcon),
                  label: Text(tab.label),
                ),
            ],
          ),
          const VerticalDivider(width: 1),
          Expanded(child: tabs),
          const VerticalDivider(width: 1),
          SizedBox(
            width: 360,
            child: SafeArea(
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 12, 8, 0),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Now Playing',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                        const NowPlayingActions(),
                      ],
                    ),
                  ),
                  const Expanded(child: NowPlayingView()),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _selectTab(int index) => setState(() => _tab = index);

  /// Shows scan results and playback problems as snackbars, whichever tab
  /// is open.
  void _listenForMessages() {
    ref.listen(libraryProvider.select((s) => s.message), (_, message) {
      if (message == null) return;
      _showSnackBar(
        message,
        // If the user said "Don't allow" before, Android won't ask again;
        // the permission has to be switched on in the app's settings.
        action: message == permissionDeniedMessage
            ? SnackBarAction(
                label: 'Settings',
                onPressed: openPermissionSettings,
              )
            : null,
      );
    });
    ref.listen(failedSongProvider, (_, failed) {
      final song = failed.value;
      if (song != null) {
        _showSnackBar("Skipped \"${song.title}\": can't play this file");
      }
    });
  }

  void _showSnackBar(String message, {SnackBarAction? action}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message), action: action));
  }
}

/// Fades the new tab in when the tab changes. The tabs stay alive
/// underneath, so each keeps its scroll position and search.
class _TabFade extends StatefulWidget {
  const _TabFade({required this.index, required this.child});

  final int index;
  final Widget child;

  @override
  State<_TabFade> createState() => _TabFadeState();
}

class _TabFadeState extends State<_TabFade>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 150),
    value: 1,
  );
  late final _opacity = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOut,
  );

  @override
  void didUpdateWidget(_TabFade old) {
    super.didUpdateWidget(old);
    if (widget.index != old.index && !MediaQuery.disableAnimationsOf(context)) {
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _opacity.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      FadeTransition(opacity: _opacity, child: widget.child);
}

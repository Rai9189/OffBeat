import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../core/layout.dart';
import '../core/theme.dart';
import '../models/playlist.dart';
import '../providers/library_provider.dart';
import '../providers/play_count_provider.dart';
import '../providers/playback_memory_provider.dart';
import '../providers/player_provider.dart';
import '../providers/playlist_provider.dart';
import '../providers/sound_provider.dart';
import '../services/audio_permission.dart';
import '../services/home_widget.dart';
import '../services/lyrics_loader.dart';
import '../widgets/cover_art.dart';
import '../widgets/empty_state.dart';
import '../widgets/floating_tabs.dart';
import '../widgets/glass.dart';
import '../widgets/mini_player.dart';
import '../widgets/lyrics_view.dart';
import '../widgets/now_playing_view.dart';
import '../widgets/player_controls.dart';
import '../widgets/queue_sheet.dart';
import '../widgets/sleep_timer_button.dart';
import '../widgets/song_list.dart';
import '../widgets/song_tile.dart';
import '../widgets/sound_sheet.dart';
import 'favorites_screen.dart';
import 'home_tab.dart';
import 'library_screen.dart';
import 'now_playing_screen.dart';
import 'playlist_detail_screen.dart';
import 'playlists_screen.dart';
import 'settings_screen.dart';
import '../widgets/toast.dart';

/// App shell: the tabs plus navigation and player. Phones get a bottom bar
/// and mini player; wide windows a sidebar and a Now Playing panel.
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  int _tab = 0;

  static const _libraryTab = 1;

  static const _tabs = [
    (
      icon: Icons.home_outlined,
      selectedIcon: Icons.home_rounded,
      label: 'Home',
      screen: HomeTab(),
    ),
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
    ref.watch(homeWidgetProvider);
    ref.watch(mediaFavoriteProvider);
    ref.watch(lyricsAheadProvider);
    _listenForMessages();
    // Ctrl+F jumps to the library, which then opens its search field.
    ref.listen(searchRequestProvider, (_, _) => _selectTab(_libraryTab));

    // On a phone the tabs also follow a swipe, except while songs are
    // being selected (a stray swipe would lose the selection).
    final swipe =
        MediaQuery.sizeOf(context).width <= wideLayoutWidth &&
        !ref.watch(selectingSongsProvider);
    final tabs = _TabFade(
      // Keeps each tab's scroll and search when a turned phone or a resized
      // window switches between the two layouts.
      key: _tabsKey,
      index: _tab,
      fade: _tappedTab,
      child: NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          // The pages themselves, not the lists and shelves inside them.
          if (notification.depth == 0 &&
              notification.metrics.axis == Axis.horizontal) {
            if (notification is ScrollStartNotification &&
                notification.dragDetails != null) {
              setState(() => _swiping = true);
            } else if (notification is ScrollEndNotification && _swiping) {
              setState(() => _swiping = false);
            }
          }
          return false;
        },
        child: PageView(
          controller: _pages,
          physics: swipe
              ? const PageScrollPhysics()
              : const NeverScrollableScrollPhysics(),
          onPageChanged: (index) {
            if (index == _tab) return;
            setState(() {
              _tab = index;
              _folded = false;
              _tappedTab = false;
            });
          },
          children: [for (final tab in _tabs) _KeepAlive(child: tab.screen)],
        ),
      ),
    );

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: LayoutBuilder(
        builder: (context, constraints) =>
            constraints.maxWidth > wideLayoutWidth
            // A phone on its side is too short for the playlists, so it gets
            // the slim icon-only sidebar.
            ? _buildWide(
                tabs,
                extendedRail:
                    constraints.maxWidth > 1100 && constraints.maxHeight > 560,
              )
            : _buildNarrow(tabs),
      ),
    );
  }

  /// When Back last asked to be pressed again to leave.
  DateTime? _backAt;

  /// Back on the main screen: steps back instead of closing the app at
  /// once. Other screens on top (a selection, a page in the laptop layout)
  /// handle Back first.
  void _back() {
    if (ref.read(selectingSongsProvider)) return;
    if (_content.currentState?.canPop() ?? false) return;
    if (_tab != 0) {
      _selectTab(0);
      return;
    }
    final now = DateTime.now();
    final last = _backAt;
    if (last != null && now.difference(last) < _exitWindow) {
      SystemNavigator.pop();
      return;
    }
    _backAt = now;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(toast('Press back again to exit', duration: _exitWindow));
  }

  static const _exitWindow = Duration(seconds: 2);

  /// Phones: tabs, with the mini player and tab bar floating over them as
  /// glass pills; the list scrolls on underneath. Scrolling down folds both
  /// into one slim pill to give the list more room; scrolling up, or a tap
  /// on the tab button, unfolds them.
  Widget _buildNarrow(Widget tabs) {
    final systemBar = MediaQuery.viewPaddingOf(context).bottom;
    void openPlayer() => Navigator.of(context).push(NowPlayingScreen.route());
    final tab = _tabs[_tab];

    void search() {
      setState(() => _folded = false);
      ref.read(searchRequestProvider.notifier).request();
    }

    // The mini player in its own pill over the tab pill and a round search
    // button, like the tab bars on iPhone.
    final unfolded = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        MiniPlayer(onTap: openPlayer),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
          child: Row(
            children: [
              Expanded(
                child: ListenableBuilder(
                  listenable: _pages,
                  builder: (context, _) => FloatingTabs(
                    // Follows the finger while swiping.
                    position: _swiping && _pages.hasClients
                        ? _pages.page
                        : null,
                    tabs: [
                      for (final tab in _tabs)
                        (
                          icon: tab.icon,
                          selectedIcon: tab.selectedIcon,
                          label: tab.label,
                        ),
                    ],
                    selected: _tab,
                    onSelect: _selectTab,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              _RoundGlassButton(
                tooltip: 'Search',
                icon: Icons.search_rounded,
                size: FloatingTabs.height,
                onTap: search,
              ),
            ],
          ),
        ),
      ],
    );

    final folded = Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
      child: Row(
        children: [
          _RoundGlassButton(
            tooltip: 'Show tabs',
            icon: tab.selectedIcon,
            selected: true,
            onTap: () => setState(() => _folded = false),
          ),
          const SizedBox(width: 8),
          Expanded(child: MiniPlayer(onTap: openPlayer, compact: true)),
          const SizedBox(width: 8),
          _RoundGlassButton(
            tooltip: 'Search',
            icon: Icons.search_rounded,
            onTap: search,
          ),
        ],
      ),
    );

    return Scaffold(
      extendBody: true,
      body: NotificationListener<UserScrollNotification>(
        onNotification: (notification) {
          // Only up-and-down lists, not the shelves that scroll sideways.
          if (notification.metrics.axis == Axis.vertical) {
            final fold = switch (notification.direction) {
              ScrollDirection.reverse => true,
              ScrollDirection.forward => false,
              ScrollDirection.idle => _folded,
            };
            if (fold != _folded) setState(() => _folded = fold);
          }
          return false;
        },
        child: tabs,
      ),
      bottomNavigationBar: MediaQuery.removePadding(
        context: context,
        removeBottom: true,
        child: Padding(
          padding: EdgeInsets.fromLTRB(4, 0, 4, systemBar + 8),
          // The height eases while the old bar fades out and the new one
          // fades in, rising a little, so folding reads as one motion.
          child: AnimatedSize(
            duration: context.motion(const Duration(milliseconds: 320)),
            curve: Curves.easeOutCubic,
            alignment: Alignment.bottomCenter,
            child: AnimatedSwitcher(
              duration: context.motion(const Duration(milliseconds: 260)),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              layoutBuilder: (current, previous) => Stack(
                alignment: Alignment.bottomCenter,
                children: [
                  // Both bars hold the mini player's cover Hero; only the
                  // new one may fly to Now Playing.
                  for (final old in previous)
                    HeroMode(enabled: false, child: old),
                  ?current,
                ],
              ),
              transitionBuilder: (child, animation) => FadeTransition(
                opacity: animation,
                child: SlideTransition(
                  position: Tween(
                    begin: const Offset(0, 0.15),
                    end: Offset.zero,
                  ).animate(animation),
                  child: child,
                ),
              ),
              // The selection's action bar takes the tab bar's place.
              child: ref.watch(selectingSongsProvider)
                  ? const SizedBox(
                      key: ValueKey('selecting'),
                      width: double.infinity,
                    )
                  : _folded
                  ? KeyedSubtree(key: const ValueKey('folded'), child: folded)
                  : KeyedSubtree(
                      key: const ValueKey('unfolded'),
                      child: unfolded,
                    ),
            ),
          ),
        ),
      ),
    );
  }

  /// Whether the phone's tab bar is folded into one slim pill.
  bool _folded = false;

  /// Laptops, wide windows and phones on their side, laid out like desktop
  /// music apps: sidebar on the left, a player bar along the bottom, and
  /// lyrics or the queue on the right when asked for. Pages opened from a
  /// tab open between the sidebar and the bar, so both stay in reach.
  Widget _buildWide(Widget tabs, {required bool extendedRail}) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Row(
                children: [
                  // A shade darker than the page, like the player bar.
                  Material(
                    color: context.colors.surfaceContainerLowest,
                    child: _Sidebar(
                      extended: extendedRail,
                      selected: _tab,
                      onSelect: _selectTab,
                      onOpenPlaylist: (id) => _content.currentState?.push(
                        PlaylistDetailScreen.route(id),
                      ),
                    ),
                  ),
                  const VerticalDivider(width: 1),
                  Expanded(
                    // Back closes an opened page before leaving the app.
                    child: NavigatorPopHandler<Object?>(
                      onPopWithResult: (_) => _content.currentState?.maybePop(),
                      child: Navigator(
                        key: _content,
                        pages: [
                          MaterialPage(
                            key: const ValueKey('tabs'),
                            child: tabs,
                          ),
                        ],
                        onDidRemovePage: (_) {},
                      ),
                    ),
                  ),
                  if (_panel case final panel?) ...[
                    const VerticalDivider(width: 1),
                    SizedBox(
                      width: 340,
                      child: _SidePanel(
                        panel: panel,
                        onClose: () => setState(() => _panel = null),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            _PlayerBar(
              panel: _panel,
              onPanel: (panel) =>
                  setState(() => _panel = _panel == panel ? null : panel),
            ),
          ],
        ),
      ),
    );
  }

  final _tabsKey = GlobalKey();

  /// Pages opened from a tab, in the laptop layout.
  final _content = GlobalKey<NavigatorState>();

  /// Lyrics or queue on the right, in the laptop layout.
  _Panel? _panel;

  void _selectTab(int index) {
    // Back to the tab itself, from any page opened on top of it.
    _content.currentState?.popUntil((route) => route.isFirst);
    setState(() {
      _tab = index;
      _folded = false;
      _tappedTab = true;
    });
    // A tap goes straight there (with a fade), not past every tab between.
    if (_pages.hasClients) _pages.jumpToPage(index);
  }

  late final _pages = PageController(initialPage: _tab);

  /// While a finger drags the tabs, so the tab bar's highlight follows it.
  bool _swiping = false;

  /// The tab changed by a tap (fades in) rather than a swipe (slides).
  bool _tappedTab = false;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  /// Shows scan results and playback problems as snackbars, whichever tab
  /// is open.
  void _listenForMessages() {
    ref.listen(libraryProvider.select((s) => s.message), (_, message) {
      if (message == null) return;
      _showSnackBar(
        message,
        // If the user said "Don't allow" before, Android won't ask again;
        // the permission has to be switched on in the app's settings.
        actionLabel: message == permissionDeniedMessage ? 'Settings' : null,
        onAction: openPermissionSettings,
      );
    });
    ref.listen(failedSongProvider, (_, failed) {
      final song = failed.value;
      if (song != null) {
        _showSnackBar(
          song.isOnline
              ? "Skipped \"${song.title}\": can't reach YouTube right now"
              : "Skipped \"${song.title}\": can't play this file",
        );
      }
    });
  }

  void _showSnackBar(
    String message, {
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        toast(message, actionLabel: actionLabel, onAction: onAction),
      );
  }
}

/// Fades the new tab in when the tab changes. The tabs stay alive
/// underneath, so each keeps its scroll position and search.
class _TabFade extends StatefulWidget {
  const _TabFade({
    super.key,
    required this.index,
    required this.child,
    this.fade = true,
  });

  final int index;
  final Widget child;

  /// Off for swipes, where the page already slides in.
  final bool fade;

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
    if (widget.index != old.index &&
        widget.fade &&
        !MediaQuery.disableAnimationsOf(context)) {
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

/// Keeps a tab alive while another is shown, so it keeps its scroll and
/// search.
class _KeepAlive extends StatefulWidget {
  const _KeepAlive({required this.child});

  final Widget child;

  @override
  State<_KeepAlive> createState() => _KeepAliveState();
}

class _KeepAliveState extends State<_KeepAlive>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}

/// What the laptop layout shows on the right.
enum _Panel { lyrics, queue }

/// The laptop layout's left column: the tabs, then your playlists. Slim,
/// icons only, when the window is small or short.
class _Sidebar extends ConsumerWidget {
  const _Sidebar({
    required this.extended,
    required this.selected,
    required this.onSelect,
    required this.onOpenPlaylist,
  });

  final bool extended;
  final int selected;
  final ValueChanged<int> onSelect;
  final ValueChanged<int> onOpenPlaylist;

  static const _tabs = _HomeScreenState._tabs;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final logo = SvgPicture.asset('assets/logo/offbeat.svg', width: 36);
    if (!extended) {
      return NavigationRail(
        selectedIndex: selected,
        onDestinationSelected: onSelect,
        labelType: NavigationRailLabelType.all,
        backgroundColor: Colors.transparent,
        leading: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: logo,
        ),
        destinations: [
          for (final tab in _tabs)
            NavigationRailDestination(
              icon: Icon(tab.icon),
              selectedIcon: Icon(tab.selectedIcon),
              label: Text(tab.label),
            ),
        ],
      );
    }

    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final playlists = ref.watch(playlistsProvider).value ?? const <Playlist>[];
    return SizedBox(
      width: 248,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 20, 8, 20),
              child: Row(
                children: [
                  logo,
                  const SizedBox(width: 12),
                  Text('OffBeat', style: textTheme.titleLarge),
                ],
              ),
            ),
            for (final (index, tab) in _tabs.indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: ListTile(
                  selected: index == selected,
                  selectedColor: colors.primary,
                  selectedTileColor: colors.primary.withValues(alpha: 0.14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(Radii.medium),
                  ),
                  leading: Icon(
                    index == selected ? tab.selectedIcon : tab.icon,
                  ),
                  title: Text(tab.label),
                  onTap: () => onSelect(index),
                ),
              ),
            if (playlists.isNotEmpty) ...[
              const Divider(height: 24),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text(
                  'Your playlists',
                  style: textTheme.labelLarge?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
              Expanded(
                child: ListView(
                  children: [
                    for (final playlist in playlists)
                      ListTile(
                        dense: true,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(Radii.medium),
                        ),
                        leading: CoverArt(
                          coverPath: playlist.coverPath,
                          title: playlist.name,
                          size: 36,
                        ),
                        title: Text(
                          playlist.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          '${playlist.songCount} '
                          '${playlist.songCount == 1 ? 'song' : 'songs'}',
                          style: TextStyle(color: colors.onSurfaceVariant),
                        ),
                        onTap: () => onOpenPlaylist(playlist.id),
                      ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The laptop layout's player along the bottom: the song on the left, the
/// controls and seek bar in the middle, the extras on the right.
class _PlayerBar extends ConsumerWidget {
  const _PlayerBar({required this.panel, required this.onPanel});

  final _Panel? panel;
  final ValueChanged<_Panel> onPanel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final song = ref.watch(currentSongProvider).value;
    if (song == null) return const SizedBox.shrink();
    final colors = context.colors;
    void openNowPlaying() =>
        Navigator.of(context).push(NowPlayingScreen.route());

    return Material(
      color: colors.surfaceContainerLowest,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        child: Row(
          children: [
            Expanded(
              flex: 3,
              child: Row(
                children: [
                  // The cover and title open the full player, as in other
                  // desktop music apps.
                  Flexible(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(Radii.small),
                      onTap: openNowPlaying,
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            CoverArt(
                              coverPath: song.coverPath,
                              title: song.title,
                              artist: song.artist,
                              size: 56,
                            ),
                            const SizedBox(width: 12),
                            Flexible(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  SongTitle(song: song),
                                  Text(
                                    song.artist,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: colors.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  FavoriteButton(song: song),
                ],
              ),
            ),
            Expanded(
              flex: 4,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 320),
                    child: const PlayerControls(showModes: true, dense: true),
                  ),
                  PlayingSeekBar(fallback: song.duration, inline: true),
                ],
              ),
            ),
            Expanded(
              flex: 3,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  IconButton(
                    tooltip: 'Lyrics',
                    isSelected: panel == _Panel.lyrics,
                    icon: const Icon(Icons.lyrics_outlined),
                    selectedIcon: const Icon(Icons.lyrics_rounded),
                    onPressed: () => onPanel(_Panel.lyrics),
                  ),
                  IconButton(
                    tooltip: 'Queue',
                    isSelected: panel == _Panel.queue,
                    icon: const Icon(Icons.queue_music_outlined),
                    onPressed: () => onPanel(_Panel.queue),
                  ),
                  const SleepTimerButton(),
                  IconButton(
                    tooltip: 'Sound',
                    icon: const Icon(Icons.graphic_eq_rounded),
                    onPressed: () => showSoundSheet(context),
                  ),
                  IconButton(
                    tooltip: 'Full player',
                    icon: const Icon(Icons.open_in_full_rounded),
                    onPressed: openNowPlaying,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Lyrics or the queue, beside the page in the laptop layout.
class _SidePanel extends ConsumerWidget {
  const _SidePanel({required this.panel, required this.onClose});

  final _Panel panel;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final song = ref.watch(currentSongProvider).value;
    final lyrics = song == null
        ? Lyrics.none
        : ref.watch(lyricsProvider(song.path)).value ?? Lyrics.none;
    // Still being read: blank for a moment rather than "No lyrics".
    final loading =
        song != null &&
        ref.watch(lyricsProvider(song.path)).isLoading &&
        !ref.watch(lyricsProvider(song.path)).hasValue;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 8, 0),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  panel == _Panel.lyrics ? 'Lyrics' : 'Queue',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              IconButton(
                tooltip: 'Close',
                icon: const Icon(Icons.close_rounded),
                onPressed: onClose,
              ),
            ],
          ),
        ),
        Expanded(
          child: switch (panel) {
            _Panel.queue => const QueueView(),
            _ when loading => const SizedBox.shrink(),
            _ when song == null || lyrics.isEmpty => const EmptyState(
              icon: Icons.lyrics_outlined,
              title: 'No lyrics',
              hint: 'Find lyrics for this song with ⋮ › Edit tags & details.',
            ),
            _ => Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: LyricsView(
                // A new view when the song or its lyrics change.
                key: ValueKey((song.path, lyrics.text)),
                lyrics: lyrics,
                songPath: song.path,
              ),
            ),
          },
        ),
      ],
    );
  }
}

/// A round glass button beside the folded mini player.
class _RoundGlassButton extends StatelessWidget {
  const _RoundGlassButton({
    required this.tooltip,
    required this.icon,
    required this.onTap,
    this.selected = false,
    this.size = 52,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onTap;
  final bool selected;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Glass(
      color: context.colors.glassRaised,
      borderRadius: BorderRadius.circular(Radii.pill),
      outlined: true,
      child: Material(
        type: MaterialType.transparency,
        child: SizedBox.square(
          dimension: size,
          child: IconButton(
            tooltip: tooltip,
            iconSize: 26,
            color: selected ? context.colors.primary : null,
            icon: Icon(icon),
            onPressed: onTap,
          ),
        ),
      ),
    );
  }
}

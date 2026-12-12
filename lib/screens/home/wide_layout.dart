part of '../home_screen.dart';

/// The laptop layout's left column: the tabs, then your playlists. Slim,
/// icons only, when the window is small or short.
class _Sidebar extends ConsumerWidget {
  const _Sidebar({
    required this.extended,
    required this.selected,
    required this.downloadOpen,
    required this.onSelect,
    required this.onOpenPlaylist,
    required this.onOpenDownload,
  });

  final bool extended;
  final int selected;

  /// The Download page is open, so it is lit instead of [selected].
  final bool downloadOpen;
  final ValueChanged<int> onSelect;
  final ValueChanged<int> onOpenPlaylist;

  /// Opens the Download page (Windows only: yt-dlp runs there).
  final VoidCallback onOpenDownload;

  static const _tabs = _HomeScreenState._tabs;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final logo = SvgPicture.asset('assets/logo/offbeat.svg', width: 36);
    if (!extended) {
      final rail = NavigationRail(
        selectedIndex: downloadOpen ? null : selected,
        onDestinationSelected: onSelect,
        labelType: NavigationRailLabelType.all,
        backgroundColor: Colors.transparent,
        leading: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: logo,
        ),
        trailing: Platform.isWindows
            ? Column(
                children: [
                  IconButton(
                    tooltip: 'Download',
                    isSelected: downloadOpen,
                    icon: const Icon(Icons.download_rounded),
                    onPressed: onOpenDownload,
                  ),
                  Text(
                    'Download',
                    style: Theme.of(context).textTheme.labelMedium,
                  ),
                ],
              )
            : null,
        destinations: [
          for (final tab in _tabs)
            NavigationRailDestination(
              icon: Icon(tab.icon),
              selectedIcon: Icon(tab.selectedIcon),
              label: Text(tab.label),
            ),
        ],
      );
      // A short window (a phone on its side) scrolls the rail rather than
      // cutting off its last buttons.
      return LayoutBuilder(
        builder: (context, box) => SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: box.maxHeight),
            child: IntrinsicHeight(child: rail),
          ),
        ),
      );
    }

    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final playlists = ref.watch(playlistsProvider).value ?? const <Playlist>[];
    final lit = downloadOpen ? -1 : selected;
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
                  selected: index == lit,
                  selectedColor: colors.primary,
                  selectedTileColor: colors.primary.withValues(alpha: 0.14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(Radii.medium),
                  ),
                  leading: Icon(index == lit ? tab.selectedIcon : tab.icon),
                  title: Text(tab.label),
                  onTap: () => onSelect(index),
                ),
              ),
            if (Platform.isWindows)
              ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(Radii.medium),
                ),
                selected: downloadOpen,
                selectedColor: colors.primary,
                selectedTileColor: colors.primary.withValues(alpha: 0.14),
                leading: const Icon(Icons.download_rounded),
                title: const Text('Download'),
                onTap: onOpenDownload,
              ),
            // Always there, so the column is never just empty space: the
            // playlists, and a way to start one.
            ...[
              const Divider(height: 24),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 4, 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Your playlists',
                        style: textTheme.labelLarge?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'New playlist',
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.add_rounded),
                      onPressed: () async {
                        final id = await createPlaylist(context, ref);
                        if (id != null) onOpenPlaylist(id);
                      },
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  children: [
                    if (playlists.isEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                        child: Text(
                          'Make a playlist with +, then add songs from their ⋮ menu.',
                          style: textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ),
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
            // While the laptop waits for the phone.
            const SyncHostRow(),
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

  final SidePanel? panel;
  final ValueChanged<SidePanel> onPanel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final song = ref.watch(currentSongProvider).value;
    if (song == null) return const SizedBox.shrink();
    final colors = context.colors;
    void openNowPlaying() =>
        Navigator.of(context).push(NowPlayingScreen.route(wide: true));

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
                        // The next song slides in softly, not all at once.
                        child: SongSwap(
                          rise: 0.3,
                          child: Row(
                            key: ValueKey(song.path),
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
                                      song.artistLine,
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
              // A small window has the volume slider pop up from its
              // button, so the last buttons aren't cut off.
              child: LayoutBuilder(
                builder: (context, box) => Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    IconButton(
                      tooltip: 'Lyrics (C)',
                      isSelected: panel == SidePanel.lyrics,
                      icon: const Icon(Icons.lyrics_outlined),
                      selectedIcon: const Icon(Icons.lyrics_rounded),
                      onPressed: () => onPanel(SidePanel.lyrics),
                    ),
                    IconButton(
                      tooltip: 'Queue (Q)',
                      isSelected: panel == SidePanel.queue,
                      icon: const Icon(Icons.queue_music_outlined),
                      onPressed: () => onPanel(SidePanel.queue),
                    ),
                    VolumeControl(popup: box.maxWidth < 430),
                    const SleepTimerButton(),
                    IconButton(
                      tooltip: 'Sound',
                      icon: const Icon(Icons.graphic_eq_rounded),
                      onPressed: () => showSoundSheet(context),
                    ),
                    IconButton(
                      tooltip: 'Full player (F)',
                      icon: const Icon(Icons.open_in_full_rounded),
                      onPressed: openNowPlaying,
                    ),
                  ],
                ),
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

  final SidePanel panel;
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
    // The queue has its own title row, with the close button in it.
    if (panel == SidePanel.queue) {
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: QueueView(onClose: onClose),
      );
    }
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 8, 0),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Lyrics',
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
            _ when loading => const SizedBox.shrink(),
            _ when song == null => const EmptyState(
              icon: Icons.lyrics_outlined,
              title: 'Nothing playing',
              hint: 'Play a song to see its lyrics here.',
            ),
            _ when lyrics.isEmpty => const EmptyState(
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
                compact: true,
              ),
            ),
          },
        ),
      ],
    );
  }
}

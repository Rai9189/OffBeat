import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:path/path.dart' as p;

import '../core/layout.dart';
import '../core/theme.dart';
import '../core/utils/song_filter.dart';
import '../providers/browse_provider.dart';
import '../providers/library_provider.dart';
import '../widgets/collection_header.dart';
import '../widgets/cover_art.dart';
import '../widgets/empty_state.dart';
import '../widgets/glass.dart';
import '../widgets/shelf.dart';
import '../widgets/song_list.dart';
import '../widgets/search_highlight.dart';
import '../widgets/sort_sheet.dart';
import 'album_screen.dart';
import 'library_settings_screen.dart';

/// All songs with search and sort, or a welcome screen when the library is
/// still empty.
class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key});

  @override
  ConsumerState<LibraryScreen> createState() => LibraryScreenState();
}

class LibraryScreenState extends ConsumerState<LibraryScreen> {
  final _searchController = TextEditingController();
  final _searchFocus = FocusNode();

  /// While pulling to refresh, its own spinner is the only one shown.
  bool _refreshing = false;

  _View _view = _View.songs;

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  /// Focuses the search field (Ctrl+F); the list scrolls to show it.
  void startSearch() => _searchFocus.requestFocus();

  @override
  void initState() {
    super.initState();
    // Tabs are built when first shown: when a search (Ctrl+F, the search
    // button) is what brought the library up, open its field now.
    if (ref.read(searchRequestProvider) > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) startSearch();
      });
    }
  }

  Future<void> _refresh() async {
    setState(() => _refreshing = true);
    try {
      await ref.read(libraryProvider.notifier).rescan();
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  void _clearSearch() {
    _searchController.clear();
    ref.read(librarySearchProvider.notifier).set('');
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(searchRequestProvider, (_, _) {
      if (ref.read(allSongsProvider).value?.isNotEmpty ?? false) startSearch();
    });
    final library = ref.watch(libraryProvider);
    // Hidden folders don't count: hiding everything is not an empty library.
    final hasSongs = ref.watch(
      allSongsProvider.select((songs) => songs.value?.isNotEmpty ?? false),
    );
    final visibleSongs = ref.watch(visibleSongsProvider);
    final totalSongs = ref.watch(
      songsProvider.select((songs) => songs.value?.length ?? 0),
    );
    final sort = ref.watch(librarySortProvider);
    final query = ref.watch(librarySearchProvider);
    final scanning = library.isScanning
        ? const PreferredSize(
            preferredSize: Size.fromHeight(2),
            child: LinearProgressIndicator(minHeight: 2),
          )
        : null;

    if (!hasSongs) {
      return Scaffold(
        appBar: AppBar(title: const Text('Library'), bottom: scanning),
        body: EmptyLibrary(isScanning: library.isScanning),
      );
    }

    final searching = query.trim().isNotEmpty;
    // On a laptop the table's column headers sort; this button is only
    // for the orders without a column (folder, size, random), and says so:
    // a bare arrow looked like a second way to do the same.
    final sortButton = context.isWideLayout
        ? TextButton.icon(
            onPressed: () => showSortSheet(context),
            icon: const Icon(Icons.swap_vert_rounded),
            label: const Text('More sorting'),
          )
        : TextButton.icon(
            onPressed: () => showSortSheet(context),
            icon: const Icon(Icons.swap_vert_rounded),
            label: Text(sort.by.label),
          );
    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ViewChips(
          selected: _view,
          onSelect: (view) => setState(() => _view = view),
        ),
        if (_view == _View.songs && searching) _GroupedMatches(query: query),
      ],
    );

    if (_view != _View.songs) {
      return Scaffold(
        body: CustomScrollView(
          slivers: [
            SearchSliverAppBar(
              title: const Text('Library'),
              search: _searchField(),
              keepSearch: query.isNotEmpty,
            ),
            SliverToBoxAdapter(child: header),
            SliverEnter(
              key: ValueKey(_view),
              sliver: switch (_view) {
                _View.albums => _albumGrid(query),
                _View.artists => _artistGrid(query),
                _ => _folderList(query),
              },
            ),
            SliverToBoxAdapter(
              child: SizedBox(height: MediaQuery.paddingOf(context).bottom),
            ),
          ],
        ),
      );
    }

    return Scaffold(
      body: SearchHighlight(
        query: query,
        child: SongList(
          title: 'Library',
          from: searching ? 'Search “${query.trim()}”' : null,
          appBarActions: [sortButton, const SizedBox(width: 8)],
          songs: visibleSongs,
          countLabel: searching
              ? songCountLabel(visibleSongs.length, totalSongs)
              : songsAndLength(visibleSongs),
          empty: searching
              ? EmptyState(
                  icon: Icons.search_off_rounded,
                  title: 'No songs match',
                  hint:
                      'Try another word, or check the hidden folders in '
                      'Settings.',
                )
              : const AllSongsHidden(),
          scanning: library.isScanning && !_refreshing,
          onRefresh: _refresh,
          letterOf: sort.by.isText ? (song) => sortLetter(song, sort)! : null,
          // Laptop table: a column header orders by it, again reverses.
          sort: sort,
          onSort: (by) => ref
              .read(librarySortProvider.notifier)
              .set(
                sort.by == by
                    ? sort.copyWith(reversed: !sort.reversed)
                    : sort.copyWith(by: by, reversed: false),
              ),
          floatingHeader: _searchField(),
          keepFloatingHeader: query.isNotEmpty,
          header: header,
          enter: true,
        ),
      ),
    );
  }

  /// Slides back in as soon as the list is scrolled back a little, so
  /// searching is in reach from anywhere; it searches whichever chip is
  /// chosen.
  Widget _searchField() => Padding(
    padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
    child: TextField(
      controller: _searchController,
      focusNode: _searchFocus,
      textInputAction: TextInputAction.search,
      onTapOutside: (_) => _searchFocus.unfocus(),
      decoration: InputDecoration(
        hintText: switch (_view) {
          _View.songs => 'Search songs, artists, albums',
          _View.albums => 'Search albums',
          _View.artists => 'Search artists',
          _View.folders => 'Search folders',
        },
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(vertical: 12),
        prefixIcon: const Icon(Icons.search_rounded),
        border: _pill,
        enabledBorder: _pill,
        focusedBorder: _pill,
        suffixIcon: ListenableBuilder(
          listenable: _searchController,
          builder: (context, _) => _searchController.text.isEmpty
              ? const SizedBox.shrink()
              : IconButton(
                  tooltip: 'Clear',
                  icon: const Icon(Icons.close_rounded),
                  onPressed: _clearSearch,
                ),
        ),
      ),
      onChanged: ref.read(librarySearchProvider.notifier).set,
    ),
  );

  Widget _albumGrid(String query) {
    final albums = [
      for (final album in ref.watch(albumsProvider))
        if (matchesSearch('${album.name}\n${album.artist}', query)) album,
    ];
    if (albums.isEmpty) return _nothing('No albums', 'albums');
    return CoverGrid(
      itemCount: albums.length,
      maxCardWidth: 180,
      itemBuilder: (size, i) => AlbumCard(album: albums[i], size: size),
    );
  }

  Widget _artistGrid(String query) {
    final artists = [
      for (final artist in ref.watch(artistsProvider))
        if (matchesSearch(artist.name, query)) artist,
    ];
    if (artists.isEmpty) return _nothing('No artists', 'artists');
    return CoverGrid(
      itemCount: artists.length,
      maxCardWidth: 130,
      lines: 1,
      titleLines: 2,
      itemBuilder: (size, i) =>
          ArtistCard(artist: artists[i], size: size, titleLines: 2),
    );
  }

  Widget _folderList(String query) {
    final hidden = ref.watch(hiddenFoldersProvider);
    final folders = [
      for (final MapEntry(key: path, value: count)
          in ref.watch(songFoldersProvider).entries)
        if (!hidden.contains(path) && matchesSearch(path, query))
          (path: path, count: count),
    ];
    if (folders.isEmpty) return _nothing('No folders', 'folders');
    return SliverList.builder(
      itemCount: folders.length,
      itemBuilder: (context, i) {
        final folder = folders[i];
        return ListTile(
          leading: const SizedBox.square(
            dimension: 52,
            child: Icon(Icons.folder_outlined),
          ),
          title: Text(
            p.basename(folder.path),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(
            '${folder.count} ${folder.count == 1 ? 'song' : 'songs'} · '
            '${p.dirname(folder.path)}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: context.colors.onSurfaceVariant),
          ),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () =>
              Navigator.of(context).push(FolderScreen.route(folder.path)),
        );
      },
    );
  }

  Widget _nothing(String title, String what) => SliverFillRemaining(
    hasScrollBody: false,
    child: EmptyState(
      icon: Icons.search_off_rounded,
      title: title,
      hint: ref.read(librarySearchProvider).trim().isEmpty
          ? 'Songs need $what tags to show up here.'
          : 'Try another word.',
    ),
  );
}

/// What the Library shows: songs, or the songs grouped another way.
enum _View {
  songs('Songs'),
  albums('Albums'),
  artists('Artists'),
  folders('Folders');

  const _View(this.label);

  final String label;
}

/// Songs · Albums · Artists · Folders, under the search field.
class _ViewChips extends StatelessWidget {
  const _ViewChips({required this.selected, required this.onSelect});

  final _View selected;
  final ValueChanged<_View> onSelect;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Row(
        children: [
          for (final view in _View.values)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                label: Text(view.label),
                selected: view == selected,
                showCheckmark: false,
                shape: const StadiumBorder(),
                side: BorderSide.none,
                backgroundColor: colors.surfaceContainerHigh,
                selectedColor: colors.onSurface,
                labelStyle: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: view == selected ? colors.surface : colors.onSurface,
                ),
                onSelected: (_) => onSelect(view),
              ),
            ),
        ],
      ),
    );
  }
}

/// Artists and albums whose name matches the search, above the songs, so
/// one tap opens their page.
class _GroupedMatches extends ConsumerWidget {
  const _GroupedMatches({required this.query});

  final String query;

  static const _most = 3;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final artists = ref
        .watch(artistsProvider)
        .where((artist) => matchesSearch(artist.name, query))
        .take(_most)
        .toList();
    final albums = ref
        .watch(albumsProvider)
        .where((album) => matchesSearch(album.name, query))
        .take(_most)
        .toList();
    if (artists.isEmpty && albums.isEmpty) return const SizedBox.shrink();

    final textTheme = Theme.of(context).textTheme;
    Widget section(String title) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Text(title, style: textTheme.titleMedium),
    );
    Widget row({
      required String? coverPath,
      required String name,
      required String detail,
      required bool round,
      required Route<void> route,
    }) => ListTile(
      contentPadding: const EdgeInsets.only(left: 16, right: 12),
      leading: CoverArt(
        coverPath: coverPath,
        title: name,
        size: 52,
        borderRadius: round ? 26 : Radii.small,
      ),
      title: Text.rich(
        highlightedSpan(context, name, query: query),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        detail,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: context.colors.onSurfaceVariant),
      ),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: () => Navigator.of(context).push(route),
    );
    String count(List<Object> songs) =>
        '${songs.length} ${songs.length == 1 ? 'song' : 'songs'}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (artists.isNotEmpty) ...[
          section('Artists'),
          for (final artist in artists)
            row(
              coverPath: artist.coverPath,
              name: artist.name,
              detail: count(artist.songs),
              round: true,
              route: ArtistScreen.route(artist.name),
            ),
        ],
        if (albums.isNotEmpty) ...[
          section('Albums'),
          for (final album in albums)
            row(
              coverPath: album.coverPath,
              name: album.name,
              detail: '${album.artist} · ${count(album.songs)}',
              round: false,
              route: AlbumScreen.route(album.name),
            ),
        ],
        section('Songs'),
      ],
    );
  }
}

const _pill = OutlineInputBorder(
  borderRadius: BorderRadius.all(Radius.circular(Radii.pill)),
  borderSide: BorderSide.none,
);

/// "12 songs", or "3 of 12 songs" while a search hides some.
String songCountLabel(int visible, int total) {
  final noun = total == 1 ? 'song' : 'songs';
  return visible == total ? '$total $noun' : '$visible of $total $noun';
}

/// When every song is hidden: says they're still there, with a way back,
/// so the library doesn't look lost.
class AllSongsHidden extends ConsumerWidget {
  const AllSongsHidden({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(
      allSongsProvider.select((songs) => songs.value?.length ?? 0),
    );
    final device = Platform.isAndroid ? 'phone' : 'computer';
    return EmptyState(
      icon: Icons.visibility_off_outlined,
      title: 'All your songs are hidden',
      hint: count == 1
          ? "1 song is hidden. It's still on this $device."
          : "$count songs are hidden. They're still on this $device.",
      action: FilledButton.tonal(
        onPressed: () => Navigator.of(context).push(HiddenScreen.route()),
        child: const Text('Show hidden songs'),
      ),
    );
  }
}

class EmptyLibrary extends ConsumerWidget {
  const EmptyLibrary({super.key, required this.isScanning});

  final bool isScanning;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // While the database is still being read at start, show nothing rather
    // than flashing "No music yet" before the songs arrive.
    final allSongs = ref.watch(allSongsProvider);
    if (!allSongs.hasValue) return const SizedBox.expand();
    // Songs there, all hidden: not a first run, so no "Welcome".
    if (!isScanning && allSongs.value!.isNotEmpty) {
      return const AllSongsHidden();
    }
    final textTheme = Theme.of(context).textTheme;
    final colors = context.colors;
    final notifier = ref.read(libraryProvider.notifier);
    final phone = Platform.isAndroid;

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 32, 24, 32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              SvgPicture.asset(
                'assets/logo/offbeat.svg',
                width: 72,
                height: 72,
                semanticsLabel: 'OffBeat logo',
              ),
              const SizedBox(height: 20),
              Text(
                isScanning ? 'Looking for music…' : 'Welcome to OffBeat',
                style: textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                isScanning
                    ? 'Going through your folders. With a big collection '
                          'this takes a minute.'
                    : phone
                    ? 'Your music, on this phone, without internet. '
                          'Where is it?'
                    : 'Your music, on this computer, without internet. '
                          'Where is it?',
                style: textTheme.bodyLarge?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 24),
              if (isScanning)
                const _ScanProgress()
              else ...[
                _StartCard(
                  icon: Icons.radar_outlined,
                  title: 'Scan my music',
                  detail: phone
                      ? 'Finds every song on this phone and SD card'
                      : 'Finds every song in your Music folder',
                  primary: true,
                  onTap: notifier.scanDefaultFolders,
                ),
                const SizedBox(height: 12),
                _StartCard(
                  icon: Icons.folder_open_outlined,
                  title: 'Choose music folder',
                  detail: 'Only the folder you pick',
                  onTap: notifier.addFolder,
                ),
              ],
              const SizedBox(height: 20),
              Text(
                'MP3 · FLAC · M4A · OGG · Opus · WAV',
                style: textTheme.labelMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                  letterSpacing: 0.4,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A way to add music: an icon key, what it does, and what it covers.
class _StartCard extends StatelessWidget {
  const _StartCard({
    required this.icon,
    required this.title,
    required this.detail,
    required this.onTap,
    this.primary = false,
  });

  final IconData icon;
  final String title;
  final String detail;
  final VoidCallback onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    return Material(
      color: primary
          ? colors.primary.withValues(alpha: 0.12)
          : colors.surfaceContainer,
      borderRadius: BorderRadius.circular(Radii.large),
      child: InkWell(
        borderRadius: BorderRadius.circular(Radii.large),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: primary ? colors.primary : colors.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(Radii.medium),
                ),
                child: Icon(
                  icon,
                  color: primary ? colors.onPrimary : colors.onSurface,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: textTheme.titleMedium),
                    Text(
                      detail,
                      style: textTheme.bodyMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: colors.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}

/// The first scan's bar: moving while the files are counted, then filling
/// up, with how many songs are read so far.
class _ScanProgress extends ConsumerWidget {
  const _ScanProgress();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final progress = ref.watch(libraryProvider.select((l) => l.progress));
    final total = progress?.total ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LinearProgressIndicator(
          value: total == 0 ? null : progress!.done / total,
        ),
        const SizedBox(height: 8),
        Text(
          total == 0
              ? 'Finding songs…'
              : 'Reading ${progress!.done} of $total songs',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: context.colors.onSurfaceVariant,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

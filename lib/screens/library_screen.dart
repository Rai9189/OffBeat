import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../core/theme.dart';
import '../core/utils/song_filter.dart';
import '../providers/library_provider.dart';
import '../providers/online_provider.dart';
import '../widgets/empty_state.dart';
import '../widgets/song_list.dart';
import '../widgets/sort_sheet.dart';
import 'online_search_screen.dart';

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

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  /// Focuses the search field (Ctrl+F); the list scrolls to show it.
  void startSearch() => _searchFocus.requestFocus();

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
    final searchOnline = ref.watch(onlineProvider) && query.trim().isNotEmpty;
    void openOnline() =>
        Navigator.of(context).push(OnlineSearchScreen.route(query: query));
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

    return Scaffold(
      body: SongList(
        title: 'Library',
        songs: visibleSongs,
        countLabel: songCountLabel(visibleSongs.length, totalSongs),
        empty: EmptyState(
          icon: Icons.search_off_rounded,
          title: 'No songs match',
          hint: 'Try another word, or check the hidden folders in Settings.',
          action: searchOnline
              ? FilledButton.icon(
                  onPressed: openOnline,
                  icon: const Icon(Icons.public_rounded),
                  label: const Text('Search YouTube'),
                )
              : null,
        ),
        // While online, a search can go on to YouTube.
        footer: searchOnline
            ? ListTile(
                leading: const SizedBox.square(
                  dimension: 52,
                  child: Icon(Icons.public_rounded),
                ),
                title: Text('Search YouTube for “${query.trim()}”'),
                onTap: openOnline,
              )
            : null,
        scanning: library.isScanning && !_refreshing,
        onRefresh: _refresh,
        letterOf: sort.by.isText ? (song) => sortLetter(song, sort)! : null,
        listActions: [
          IconButton(
            tooltip: 'Sort',
            icon: const Icon(Icons.sort_rounded),
            onPressed: () => showSortSheet(context),
          ),
        ],
        // Always visible, so searching is one tap away.
        header: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: TextField(
            controller: _searchController,
            focusNode: _searchFocus,
            textInputAction: TextInputAction.search,
            onTapOutside: (_) => _searchFocus.unfocus(),
            decoration: InputDecoration(
              hintText: 'Search title or artist',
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
        ),
      ),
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

class EmptyLibrary extends ConsumerWidget {
  const EmptyLibrary({super.key, required this.isScanning});

  final bool isScanning;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    final notifier = ref.read(libraryProvider.notifier);

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SvgPicture.asset(
              'assets/logo/offbeat.svg',
              width: 120,
              height: 120,
              semanticsLabel: 'OffBeat logo',
            ),
            const SizedBox(height: 24),
            Text(
              isScanning ? 'Looking for music…' : 'No music yet',
              style: textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            Text(
              'Scan your device for MP3 files, '
              'or pick a folder with your music.',
              textAlign: TextAlign.center,
              style: textTheme.bodyMedium?.copyWith(
                color: context.colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: isScanning ? null : notifier.scanDefaultFolders,
              icon: const Icon(Icons.search_rounded),
              label: const Text('Scan my music'),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: isScanning ? null : notifier.addFolder,
              icon: const Icon(Icons.folder_open_rounded),
              label: const Text('Choose music folder'),
            ),
          ],
        ),
      ),
    );
  }
}

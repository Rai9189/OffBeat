import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../core/theme.dart';
import '../core/utils/song_filter.dart';
import '../providers/library_provider.dart';
import '../widgets/song_list.dart';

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
  bool _searching = false;

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  /// Opens the search field and focuses it (also used by Ctrl+F).
  void startSearch() {
    setState(() => _searching = true);
    _searchFocus.requestFocus();
  }

  void _stopSearch() {
    _searchController.clear();
    ref.read(librarySearchProvider.notifier).set('');
    setState(() => _searching = false);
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

    return Scaffold(
      appBar: AppBar(
        leading: _searching
            ? IconButton(
                tooltip: 'Close search',
                icon: const Icon(Icons.arrow_back_rounded),
                onPressed: _stopSearch,
              )
            : null,
        title: _searching
            ? TextField(
                controller: _searchController,
                focusNode: _searchFocus,
                // A pill, so it reads as a box to type in.
                decoration: InputDecoration(
                  hintText: 'Search title or artist',
                  filled: true,
                  fillColor: context.colors.surfaceContainer,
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
                            onPressed: () {
                              _searchController.clear();
                              ref.read(librarySearchProvider.notifier).set('');
                              _searchFocus.requestFocus();
                            },
                          ),
                  ),
                ),
                onChanged: ref.read(librarySearchProvider.notifier).set,
              )
            : const Text('OffBeat'),
        actions: [
          if (hasSongs && !_searching)
            IconButton(
              tooltip: 'Search',
              icon: const Icon(Icons.search_rounded),
              onPressed: startSearch,
            ),
          if (hasSongs)
            PopupMenuButton<SongSort>(
              tooltip: 'Sort',
              icon: const Icon(Icons.sort_rounded),
              initialValue: sort,
              onSelected: ref.read(librarySortProvider.notifier).set,
              itemBuilder: (context) => [
                for (final option in SongSort.values)
                  CheckedPopupMenuItem(
                    value: option,
                    checked: option == sort,
                    child: Text(option.label),
                  ),
              ],
            ),
          if (hasSongs && !_searching)
            IconButton(
              tooltip: 'Rescan folders',
              icon: const Icon(Icons.refresh_rounded),
              onPressed: library.isScanning
                  ? null
                  : () => ref.read(libraryProvider.notifier).rescan(),
            ),
        ],
        bottom: library.isScanning
            ? const PreferredSize(
                preferredSize: Size.fromHeight(2),
                child: LinearProgressIndicator(minHeight: 2),
              )
            : null,
      ),
      body: hasSongs
          ? SongList(
              songs: visibleSongs,
              title: songCountLabel(visibleSongs.length, totalSongs),
              emptyText: 'No songs match.',
            )
          : _EmptyLibrary(isScanning: library.isScanning),
    );
  }
}

const _pill = OutlineInputBorder(
  borderRadius: BorderRadius.all(Radius.circular(100)),
  borderSide: BorderSide.none,
);

/// "12 songs", or "3 of 12 songs" while a search hides some.
String songCountLabel(int visible, int total) {
  final noun = total == 1 ? 'song' : 'songs';
  return visible == total ? '$total $noun' : '$visible of $total $noun';
}

class _EmptyLibrary extends ConsumerWidget {
  const _EmptyLibrary({required this.isScanning});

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

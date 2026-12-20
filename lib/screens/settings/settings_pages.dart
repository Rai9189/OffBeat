part of '../settings_screen.dart';

/// Crossfade, then speed, pitch and equalizer as in the Sound sheet.
class PlaybackSettingsScreen extends StatelessWidget {
  const PlaybackSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) => const _SettingsPage(
    title: 'Playback',
    children: [
      SettingsGroup(
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(16, 8, 4, 8),
            child: CrossfadeSettings(),
          ),
        ],
      ),
      SettingsGroup(
        children: [
          Padding(padding: EdgeInsets.all(16), child: SoundSettings()),
        ],
      ),
    ],
  );
}

/// Music folders, hidden songs and rescanning.
class LibrarySettingsScreen extends ConsumerWidget {
  const LibrarySettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(libraryProvider);
    final notifier = ref.read(libraryProvider.notifier);
    final busy = library.isScanning;
    final hiddenCount =
        ref.watch(hiddenFoldersProvider).length +
        ref.watch(hiddenSongsProvider).length;
    final folderCount = library.folders.length;
    return _SettingsPage(
      title: 'Library',
      busy: busy,
      children: [
        SettingsGroup(
          children: [
            ListTile(
              leading: const Icon(Icons.folder_outlined),
              title: const Text('Music folders'),
              trailing: _CountChevron(folderCount),
              onTap: () =>
                  Navigator.of(context).push(MusicFoldersScreen.route()),
            ),
            ListTile(
              leading: const Icon(Icons.visibility_off_outlined),
              title: const Text('Hidden folders & songs'),
              trailing: _CountChevron(hiddenCount),
              onTap: () => Navigator.of(context).push(HiddenScreen.route()),
            ),
            ListTile(
              leading: const Icon(Icons.refresh_rounded),
              title: const Text('Rescan folders'),
              subtitle: const Text(
                'Find new music files and remove deleted ones',
              ),
              enabled: !busy && folderCount > 0,
              onTap: notifier.rescan,
            ),
            ListTile(
              leading: const Icon(Icons.health_and_safety_outlined),
              title: const Text('Check library'),
              subtitle: const Text(
                "Find files that aren't what their name says, or can't be read",
              ),
              enabled: !busy,
              onTap: () =>
                  Navigator.of(context).push(LibraryCheckScreen.route()),
            ),
          ],
        ),
        // Downloading runs on the laptop only.
        if (Platform.isWindows)
          SettingsGroup(
            children: [
              ListTile(
                leading: const Icon(Icons.download_for_offline_outlined),
                title: const Text('Downloads and Sync go to'),
                subtitle: Text(ref.watch(inboxProvider)),
                trailing: TextButton(
                  onPressed: busy ? null : () => _changeInbox(context, ref),
                  child: const Text('Change'),
                ),
              ),
              SwitchListTile(
                secondary: const Icon(Icons.edit_note_rounded),
                title: const Text('Edit after downloading'),
                subtitle: const Text(
                  'Open Edit song when a download finishes, to fix its '
                  'title, artist or cover',
                ),
                value: ref.watch(editAfterDownloadProvider),
                onChanged: ref.read(editAfterDownloadProvider.notifier).set,
              ),
            ],
          ),
      ],
    );
  }
}

/// Picks the folder downloads and songs from the phone go to, and says
/// what happened to the old one.
Future<void> _changeInbox(BuildContext context, WidgetRef ref) async {
  final old = ref.read(inboxProvider);
  final messenger = ScaffoldMessenger.of(context);
  final folder = await FilePicker.getDirectoryPath(
    dialogTitle: 'Choose where downloads go',
    initialDirectory: old,
  );
  if (folder == null || folder == old) return;
  await ref.read(inboxProvider.notifier).set(folder);
  showToast(
    messenger,
    'Downloads now go to $folder. Songs in the old folder stay in your '
    'library.',
  );
}

/// Lighter drawing for slower phones.
class PerformanceSettingsScreen extends ConsumerWidget {
  const PerformanceSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return _SettingsPage(
      title: 'Performance & storage',
      children: [
        const SettingsSectionHeader('Performance'),
        SettingsGroup(
          children: [
            SwitchListTile(
              secondary: const Icon(Icons.blur_off_outlined),
              title: const Text('Reduce blur'),
              subtitle: const Text(
                'Solid bars and menus, and sharp lyrics. Try it if scrolling '
                'or Now Playing stutters.',
              ),
              value: ref.watch(reduceBlurProvider),
              onChanged: ref.read(reduceBlurProvider.notifier).set,
            ),
            SwitchListTile(
              secondary: const Icon(Icons.animation_rounded),
              title: const Text('Reduce animations'),
              subtitle: const Text(
                'Pages, menus and lyrics change at once, without moving',
              ),
              value: ref.watch(reduceMotionProvider),
              onChanged: ref.read(reduceMotionProvider.notifier).set,
            ),
          ],
        ),
        const SizedBox(height: 16),
        const SettingsSectionHeader('Storage'),
        const _Storage(),
      ],
    );
  }
}

/// What OffBeat keeps on disk besides the music, and what can be freed.
class _Storage extends ConsumerStatefulWidget {
  const _Storage();

  @override
  ConsumerState<_Storage> createState() => _StorageState();
}

class _StorageState extends ConsumerState<_Storage> {
  late Future<(int, int, int)> _sizes = _measure();

  Future<(int, int, int)> _measure() async {
    var covers = 0;
    final folder = Directory(await coverCacheDir());
    if (await folder.exists()) {
      await for (final file in folder.list(recursive: true)) {
        if (file is File) covers += await file.length();
      }
    }
    if (!karaokeAvailable) return (covers, 0, 0);
    final karaoke = ref.read(karaokeProvider.notifier);
    return (covers, await karaoke.cacheSize(), await karaoke.modelSize());
  }

  static String _mb(int bytes) => bytes == 0
      ? 'Empty'
      : bytes < 1 << 20
      ? 'Under 1 MB'
      : '${(bytes / (1 << 20)).round()} MB';

  Future<void> _free(Future<void> Function() action) async {
    await action();
    if (mounted) setState(() => _sizes = _measure());
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _sizes,
    builder: (context, snapshot) {
      final (covers, songs, model) = snapshot.data ?? (0, 0, 0);
      final karaoke = ref.read(karaokeProvider.notifier);
      final measuring = !snapshot.hasData;
      String size(int bytes) => measuring ? '…' : _mb(bytes);
      return SettingsGroup(
        children: [
          ListTile(
            leading: const Icon(Icons.image_outlined),
            title: const Text('Covers'),
            subtitle: const Text(
              'Read from your songs, so the library opens fast. Kept: '
              'clearing would only read them again.',
            ),
            trailing: Text(size(covers)),
          ),
          if (karaokeAvailable) ...[
            ListTile(
              leading: const Icon(Icons.mic_external_on_outlined),
              title: const Text('Karaoke songs'),
              subtitle: Text(
                '${size(songs)} · songs without vocals, made again when '
                'needed. Up to 500 MB.',
              ),
              trailing: TextButton(
                onPressed: measuring || songs == 0
                    ? null
                    : () => _free(karaoke.clearCache),
                child: const Text('Clear'),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.memory_rounded),
              title: const Text('Karaoke model'),
              subtitle: Text(
                '${size(model)} · downloads again the next time you turn '
                'karaoke on',
              ),
              trailing: TextButton(
                onPressed: measuring || model == 0
                    ? null
                    : () => _free(karaoke.removeModel),
                child: const Text('Remove'),
              ),
            ),
          ],
        ],
      );
    },
  );
}

/// Everything worth keeping to and from one file: a fresh install, a new
/// phone, or the laptop.
class BackupSettingsScreen extends ConsumerWidget {
  const BackupSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playlists = ref.watch(playlistsProvider).value?.length ?? 0;
    final songs = ref.watch(allSongsProvider).value ?? const [];
    final favorites = songs.where((s) => s.isFavorite).length;
    final plays = songs.fold(0, (sum, s) => sum + s.playCount);
    String count(int n, String one) => '$n ${n == 1 ? one : '${one}s'}';
    return _SettingsPage(
      title: 'Backup & restore',
      children: [
        SettingsGroup(
          children: [
            ListTile(
              leading: const Icon(Icons.upload_file_outlined),
              title: const Text('Back up everything'),
              subtitle: Text(
                '${count(playlists, 'playlist')} · '
                '${count(favorites, 'favorite')} · ${count(plays, 'play')}',
              ),
              onTap: () => exportPlaylists(context, ref, everything: true),
            ),
            ListTile(
              leading: const Icon(Icons.download_rounded),
              title: const Text('Restore from file'),
              subtitle: const Text("Adds to what's here, never removes"),
              onTap: () => importPlaylists(context, ref),
            ),
          ],
        ),
        const _Footnote(
          "Song files aren't included. Restore finds your songs by file "
          'name, or by title and artist.',
        ),
      ],
    );
  }
}

/// About OffBeat: the app, the library in numbers and its favorites, and
/// when it uses the internet. Cards side by side on a laptop.
class AboutScreen extends ConsumerWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    final muted = context.colors.onSurfaceVariant;
    final songs = ref.watch(songsProvider).value ?? const <Song>[];

    // Small capitals over a card's contents, like a cassette label.
    Widget caption(String text) => Text(
      text.toUpperCase(),
      style: textTheme.labelSmall?.copyWith(color: muted, letterSpacing: 1.4),
    );

    final app = _AboutCard(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // On a tile, like the app's icon.
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: context.colors.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(Radii.large),
              ),
              child: SvgPicture.asset(
                'assets/logo/offbeat.svg',
                width: 56,
                height: 56,
              ),
            ),
            const SizedBox(height: 14),
            Text('OffBeat', style: textTheme.headlineSmall),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
              decoration: BoxDecoration(
                color: context.colors.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                'Version $appVersionLabel',
                style: textTheme.labelMedium?.copyWith(color: muted),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'Your music, on your own devices.',
              textAlign: TextAlign.center,
              style: textTheme.bodyMedium?.copyWith(color: muted),
            ),
          ],
        ),
      ),
    );

    // The library in numbers, on one card.
    final bytes = songs.fold<int>(0, (sum, song) => sum + (song.size ?? 0));
    final plays = songs.fold<int>(0, (sum, song) => sum + song.playCount);
    final length = songs.fold(
      Duration.zero,
      (sum, song) => sum + (song.duration ?? Duration.zero),
    );
    final since = songs
        .map((song) => song.addedAt)
        .whereType<DateTime>()
        .fold<DateTime?>(
          null,
          (first, date) => first == null || date.isBefore(first) ? date : first,
        );
    Widget number(String value, String label) => Expanded(
      child: Column(
        children: [
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: textTheme.headlineSmall?.copyWith(
              color: context.colors.primary,
              fontWeight: FontWeight.w700,
            ),
          ),
          Text(label, style: textTheme.bodySmall?.copyWith(color: muted)),
        ],
      ),
    );
    final library = _AboutCard(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            caption('Your library'),
            const SizedBox(height: 14),
            IntrinsicHeight(
              child: Row(
                children: [
                  number('${songs.length}', 'songs'),
                  const VerticalDivider(width: 1),
                  number(
                    length.inHours > 0
                        ? '${length.inHours} h'
                        : '${length.inMinutes} min',
                    'of music',
                  ),
                  const VerticalDivider(width: 1),
                  number(
                    bytes >= 1 << 30
                        ? '${(bytes / (1 << 30)).toStringAsFixed(1)} GB'
                        : '${bytes >> 20} MB',
                    'on disk',
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            const Divider(height: 1),
            const SizedBox(height: 12),
            Center(
              child: Text(
                [
                  '$plays plays',
                  if (since != null) 'since ${shortDate(since)}',
                ].join('  ·  '),
                style: textTheme.bodyMedium?.copyWith(color: muted),
              ),
            ),
          ],
        ),
      ),
    );

    // The most played song and artist, once something has been played.
    final played = [...songs.where((song) => song.playCount > 0)]
      ..sort((a, b) => b.playCount.compareTo(a.playCount));
    final byArtist = <String, int>{};
    for (final song in played) {
      if (song.artist == Song.unknownArtist) continue;
      byArtist[song.artist] = (byArtist[song.artist] ?? 0) + song.playCount;
    }
    final topArtist = byArtist.entries.fold<MapEntry<String, int>?>(
      null,
      (best, e) => best == null || e.value > best.value ? e : best,
    );
    // A big cover on top on a phone; beside the text on a laptop, where a
    // cover as wide as half the window would be too much.
    Widget Function(bool wide) top(
      String label,
      String? cover,
      String title,
      int count,
    ) => (wide) {
      final text = [
        caption(label),
        const SizedBox(height: 4),
        Text(
          title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: textTheme.titleMedium,
        ),
        Text(
          '$count plays',
          style: textTheme.bodySmall?.copyWith(color: muted),
        ),
      ];
      return _AboutCard(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: wide
              ? Row(
                  children: [
                    CoverArt(coverPath: cover, title: title, size: 96),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: text,
                      ),
                    ),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    CoverArt(coverPath: cover, title: title),
                    const SizedBox(height: 10),
                    ...text,
                  ],
                ),
        ),
      );
    };
    final favorites = [
      if (topArtist != null)
        top(
          'Top artist',
          played
              .where((s) => s.artist == topArtist.key && s.coverPath != null)
              .firstOrNull
              ?.coverPath,
          topArtist.key,
          topArtist.value,
        ),
      if (played.firstOrNull case final song?)
        top('Top song', song.coverPath, song.title, song.playCount),
    ];

    final privacy = _AboutCard(
      child: Column(
        children: [
          const ListTile(
            leading: Icon(Icons.lock_outline_rounded),
            title: Text('No account, no tracking'),
            subtitle: Text('Plays the music files on this device'),
          ),
          ListTile(
            leading: const Icon(Icons.public_outlined),
            title: const Text('Internet only when you ask'),
            subtitle: Text(
              Platform.isWindows
                  ? 'Covers from iTunes, lyrics from LRCLIB, songs from '
                        'YouTube, and the karaoke model once'
                  : 'Covers from iTunes, lyrics from LRCLIB',
            ),
          ),
          const ListTile(
            leading: Icon(Icons.wifi_rounded),
            title: Text('Sync stays at home'),
            subtitle: Text('Phone and laptop talk over your own Wi-Fi'),
          ),
        ],
      ),
    );
    final more = _AboutCard(
      child: Column(
        children: [
          ListTile(
            leading: const Icon(Icons.description_outlined),
            title: const Text('Open-source licenses'),
            subtitle: const Text('The libraries OffBeat is built with'),
            trailing: Icon(Icons.chevron_right_rounded, color: muted),
            onTap: () => showLicensePage(
              context: context,
              applicationName: 'OffBeat',
              applicationVersion: appVersionLabel,
            ),
          ),
          if (Platform.isWindows)
            ListTile(
              leading: const Icon(Icons.folder_open_outlined),
              title: const Text('Open data folder'),
              subtitle: const Text(
                'The library, playlists, covers and karaoke files',
              ),
              trailing: Icon(Icons.open_in_new_rounded, color: muted),
              onTap: () async => Process.start('explorer', [
                (await getApplicationSupportDirectory()).path,
              ]),
            ),
        ],
      ),
    );

    return _SettingsPage(
      title: 'About',
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: LayoutBuilder(
            builder: (context, box) {
              final wide = box.maxWidth >= 640;
              // Side by side on a laptop, one under another on a phone.
              // [even] makes side-by-side cards equally tall.
              Widget row(List<Widget> cards, {bool even = false}) {
                if (!wide) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final (i, card) in cards.indexed) ...[
                        if (i > 0) const SizedBox(height: 12),
                        card,
                      ],
                    ],
                  );
                }
                final line = Row(
                  crossAxisAlignment: even
                      ? CrossAxisAlignment.stretch
                      : CrossAxisAlignment.start,
                  children: [
                    for (final (i, card) in cards.indexed) ...[
                      if (i > 0) const SizedBox(width: 12),
                      Expanded(child: card),
                    ],
                  ],
                );
                return even ? IntrinsicHeight(child: line) : line;
              }

              return Column(
                children: [
                  row([app, library], even: true),
                  if (favorites.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    // Two side by side even on a phone, so the covers
                    // stay a sensible size.
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final (i, card) in favorites.indexed) ...[
                          if (i > 0) const SizedBox(width: 12),
                          Expanded(child: card(wide)),
                        ],
                        if (favorites.length == 1) ...[
                          const SizedBox(width: 12),
                          const Expanded(child: SizedBox()),
                        ],
                      ],
                    ),
                  ],
                  const SizedBox(height: 12),
                  row([privacy, more]),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

/// A rounded card like the settings groups, sized by where it's placed.
class _AboutCard extends StatelessWidget {
  const _AboutCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    clipBehavior: Clip.antiAlias,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(Radii.medium),
    ),
    child: child,
  );
}

/// A quiet note under a card.
class _Footnote extends StatelessWidget {
  const _Footnote(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => settingsColumn(
    Padding(
      padding: const EdgeInsets.fromLTRB(32, 8, 32, 0),
      child: SizedBox(
        width: double.infinity,
        child: Text(
          text,
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: context.colors.onSurfaceVariant),
        ),
      ),
    ),
  );
}

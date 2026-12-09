part of '../settings_screen.dart';

/// Speed, pitch, fade and equalizer, the same as the Sound sheet.
class PlaybackSettingsScreen extends StatelessWidget {
  const PlaybackSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) => const _SettingsPage(
    title: 'Playback',
    children: [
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

/// Lighter drawing for slower phones.
class PerformanceSettingsScreen extends ConsumerWidget {
  const PerformanceSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return _SettingsPage(
      title: 'Performance',
      children: [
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
          ],
        ),
      ],
    );
  }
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

/// About OffBeat: the logo, the version, and when it uses the internet.
class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final muted = context.colors.onSurfaceVariant;
    return _SettingsPage(
      title: 'About',
      children: [
        const SizedBox(height: 24),
        Center(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(Radii.large),
            child: SvgPicture.asset(
              'assets/logo/offbeat.svg',
              width: 88,
              height: 88,
            ),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          'OffBeat',
          textAlign: TextAlign.center,
          style: textTheme.headlineSmall,
        ),
        Text(
          'Version $appVersionLabel',
          textAlign: TextAlign.center,
          style: TextStyle(color: muted),
        ),
        const SizedBox(height: 8),
        const Text('Your music, no internet.', textAlign: TextAlign.center),
        const SizedBox(height: 24),
        SettingsGroup(
          children: [
            const ListTile(
              leading: Icon(Icons.lock_outline_rounded),
              title: Text('No account, no tracking'),
              subtitle: Text('Plays the music files on this device'),
            ),
            const ListTile(
              leading: Icon(Icons.public_outlined),
              title: Text('Internet only when you ask'),
              subtitle: Text('Covers from iTunes, lyrics from LRCLIB'),
            ),
            ListTile(
              leading: const Icon(Icons.description_outlined),
              title: const Text('Open-source licenses'),
              trailing: Icon(Icons.chevron_right_rounded, color: muted),
              onTap: () => showLicensePage(
                context: context,
                applicationName: 'OffBeat',
                applicationVersion: appVersionLabel,
              ),
            ),
          ],
        ),
      ],
    );
  }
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

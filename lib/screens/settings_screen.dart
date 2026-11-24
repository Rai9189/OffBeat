import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../core/app_info.dart';
import '../core/theme.dart';
import '../providers/library_provider.dart';
import '../providers/online_provider.dart';
import '../providers/player_provider.dart';
import '../providers/theme_provider.dart';
import '../widgets/glass.dart';
import '../widgets/sound_sheet.dart';
import 'library_settings_screen.dart';
import 'playlists_screen.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(libraryProvider);
    final look = ref.watch(appearanceProvider);
    final fade = ref.watch(fadeProvider).value ?? Duration.zero;
    final reduceBlur = ref.watch(reduceBlurProvider);
    final folders = library.folders.length;
    void open(Widget page) =>
        Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));

    // A short list of what can be set, each opening its own page, with the
    // current choice on the right so most visits end right here.
    return Scaffold(
      // The list scrolls under the glass top bar.
      extendBodyBehindAppBar: true,
      appBar: settingsAppBar('Settings', busy: library.isScanning),
      body: ListView(
        children: [
          const SizedBox(height: 8),
          SettingsGroup(
            children: [
              _CategoryRow(
                icon: Icons.palette_rounded,
                title: 'Appearance',
                value: look.skin == Skin.standard
                    ? switch (look.mode) {
                        ThemeMode.dark => 'Dark',
                        ThemeMode.light => 'Light',
                        ThemeMode.system => 'System',
                      }
                    : look.skin.label,
                onTap: () => open(const AppearanceSettingsScreen()),
              ),
              _CategoryRow(
                icon: Icons.play_circle_rounded,
                title: 'Playback',
                value: fade == Duration.zero
                    ? null
                    : 'Fade ${(fade.inMilliseconds / 1000).toStringAsFixed(fade.inMilliseconds % 1000 == 0 ? 0 : 1)} s',
                onTap: () => open(const PlaybackSettingsScreen()),
              ),
              _CategoryRow(
                icon: Icons.library_music_rounded,
                title: 'Library',
                value: '$folders ${folders == 1 ? 'folder' : 'folders'}',
                onTap: () => open(const LibrarySettingsScreen()),
              ),
              _CategoryRow(
                icon: Icons.speed_rounded,
                title: 'Performance',
                value: reduceBlur ? 'Less blur' : null,
                onTap: () => open(const PerformanceSettingsScreen()),
              ),
            ],
          ),
          const SizedBox(height: 16),
          // Its own card: the one switch that changes what OffBeat is.
          if (onlineFeaturesReady) ...[
            SettingsGroup(
              children: [
                SwitchListTile(
                  secondary: const _IconKey(Icons.public_rounded),
                  title: const Text('Online features'),
                  subtitle: const Text(
                    'Search and play songs from YouTube. Off keeps OffBeat '
                    'fully offline.',
                  ),
                  value: ref.watch(onlineProvider),
                  onChanged: ref.read(onlineProvider.notifier).set,
                ),
              ],
            ),
            const SizedBox(height: 16),
          ],
          SettingsGroup(
            children: [
              _CategoryRow(
                icon: Icons.settings_backup_restore_rounded,
                title: 'Backup & restore',
                onTap: () => open(const BackupSettingsScreen()),
              ),
              _CategoryRow(
                icon: Icons.info_rounded,
                title: 'About OffBeat',
                value: 'Version $appVersion',
                onTap: () => showAboutDialog(
                  context: context,
                  applicationName: 'OffBeat',
                  applicationVersion: appVersion,
                  applicationIcon: SvgPicture.asset(
                    'assets/logo/offbeat.svg',
                    width: 48,
                    height: 48,
                  ),
                  applicationLegalese:
                      'Your music, no internet.\nPlays the MP3 files on your '
                      'device. No account, no streaming.',
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

/// Skin, theme and accent color.
class AppearanceSettingsScreen extends ConsumerWidget {
  const AppearanceSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = ref.watch(appearanceProvider);
    final appearance = ref.read(appearanceProvider.notifier);
    return _SettingsPage(
      title: 'Appearance',
      children: [
        SettingsGroup(
          children: [
            const _SubHeader('Skin'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final skin in Skin.values)
                    ChoiceChip(
                      label: Text(skin.label),
                      selected: look.skin == skin,
                      onSelected: (_) => appearance.setSkin(skin),
                    ),
                ],
              ),
            ),
            const _SubHeader('Theme'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: SegmentedButton<ThemeMode>(
                segments: const [
                  ButtonSegment(
                    value: ThemeMode.dark,
                    icon: Icon(Icons.dark_mode_rounded),
                    label: Text('Dark'),
                  ),
                  ButtonSegment(
                    value: ThemeMode.light,
                    icon: Icon(Icons.light_mode_rounded),
                    label: Text('Light'),
                  ),
                  ButtonSegment(
                    value: ThemeMode.system,
                    icon: Icon(Icons.brightness_auto_rounded),
                    label: Text('System'),
                  ),
                ],
                selected: {look.mode},
                // Only the default skin follows this setting.
                onSelectionChanged: look.skin == Skin.standard
                    ? (selection) => appearance.setMode(selection.single)
                    : null,
              ),
            ),
            if (look.skin != Skin.standard)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Text(
                  'The ${look.skin.label} skin is always '
                  '${look.skin.brightness == Brightness.dark ? 'dark' : 'light'}.',
                  style: TextStyle(color: context.colors.onSurfaceVariant),
                ),
              ),
            const SizedBox(height: 8),
            SwitchListTile(
              secondary: const Icon(Icons.palette_rounded),
              title: const Text('Color from cover'),
              subtitle: const Text(
                'The accent follows the cover of the playing song',
              ),
              value: look.accentFromCover,
              onChanged: appearance.setAccentFromCover,
            ),
            _SubHeader(
              look.accentFromCover
                  ? 'Accent color · follows the cover'
                  : 'Accent color',
            ),
            // Dimmed and off while the cover decides the color.
            Opacity(
              opacity: look.accentFromCover ? 0.4 : 1,
              child: IgnorePointer(
                ignoring: look.accentFromCover,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                  child: Wrap(
                    children: [
                      for (final (i, color) in OffBeatColors.accents.indexed)
                        _AccentDot(
                          color: color,
                          label: 'Accent color ${i + 1}',
                          selected: look.accent.toARGB32() == color.toARGB32(),
                          onTap: () => appearance.setAccent(color),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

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
              leading: const Icon(Icons.folder_rounded),
              title: const Text('Music folders'),
              trailing: _CountChevron(folderCount),
              onTap: () =>
                  Navigator.of(context).push(MusicFoldersScreen.route()),
            ),
            ListTile(
              leading: const Icon(Icons.visibility_off_rounded),
              title: const Text('Hidden folders & songs'),
              trailing: _CountChevron(hiddenCount),
              onTap: () => Navigator.of(context).push(HiddenScreen.route()),
            ),
            ListTile(
              leading: const Icon(Icons.refresh_rounded),
              title: const Text('Rescan folders'),
              subtitle: const Text(
                'Find new MP3 files and remove deleted ones',
              ),
              enabled: !busy && folderCount > 0,
              onTap: notifier.rescan,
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
              secondary: const Icon(Icons.blur_off_rounded),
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

/// Playlists to and from a file, e.g. between the phone and the laptop.
class BackupSettingsScreen extends ConsumerWidget {
  const BackupSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return _SettingsPage(
      title: 'Backup & restore',
      children: [
        SettingsGroup(
          children: [
            ListTile(
              leading: const Icon(Icons.upload_file_rounded),
              title: const Text('Export playlists'),
              subtitle: const Text('Save every playlist to a file'),
              onTap: () => exportPlaylists(context, ref),
            ),
            ListTile(
              leading: const Icon(Icons.download_rounded),
              title: const Text('Import playlists'),
              subtitle: const Text('Add the playlists from a saved file'),
              onTap: () => importPlaylists(context, ref),
            ),
          ],
        ),
      ],
    );
  }
}

/// A settings page: glass top bar, then its cards.
class _SettingsPage extends StatelessWidget {
  const _SettingsPage({
    required this.title,
    required this.children,
    this.busy = false,
  });

  final String title;
  final List<Widget> children;
  final bool busy;

  @override
  Widget build(BuildContext context) => Scaffold(
    extendBodyBehindAppBar: true,
    appBar: settingsAppBar(title, busy: busy),
    body: ListView(
      children: [
        const SizedBox(height: 8),
        ...children,
        const SizedBox(height: 24),
      ],
    ),
  );
}

/// A row of the main Settings page: icon key, name, current value, ›.
class _CategoryRow extends StatelessWidget {
  const _CategoryRow({
    required this.icon,
    required this.title,
    required this.onTap,
    this.value,
  });

  final IconData icon;
  final String title;
  final String? value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final muted = context.colors.onSurfaceVariant;
    return ListTile(
      leading: _IconKey(icon),
      title: Text(title),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (value case final value?)
            Text(value, style: TextStyle(color: muted)),
          Icon(Icons.chevron_right_rounded, color: muted),
        ],
      ),
      onTap: onTap,
    );
  }
}

/// The settings top bar, with a thin progress line while scanning.
PreferredSizeWidget settingsAppBar(String title, {required bool busy}) =>
    AppBar(
      title: Text(title),
      backgroundColor: Colors.transparent,
      flexibleSpace: const Glass(),
      bottom: busy
          ? const PreferredSize(
              preferredSize: Size.fromHeight(2),
              child: LinearProgressIndicator(minHeight: 2),
            )
          : null,
    );

/// Rows that belong together, on one rounded card.
class SettingsGroup extends StatelessWidget {
  const SettingsGroup({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Radii.medium),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    );
  }
}

class SettingsSectionHeader extends StatelessWidget {
  const SettingsSectionHeader(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 24, 16, 8),
      child: Text(
        title,
        style: Theme.of(context).textTheme.labelLarge
            ?.copyWith(color: context.colors.primary),
      ),
    );
  }
}

/// "2 ›" at the end of a row that opens another page.
class _CountChevron extends StatelessWidget {
  const _CountChevron(this.count);

  final int count;

  @override
  Widget build(BuildContext context) {
    final color = context.colors.onSurfaceVariant;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (count > 0) Text('$count', style: TextStyle(color: color)),
        Icon(Icons.chevron_right_rounded, color: color),
      ],
    );
  }
}

class _SubHeader extends StatelessWidget {
  const _SubHeader(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Text(title, style: Theme.of(context).textTheme.titleSmall),
    );
  }
}

/// A round color swatch; the chosen one shows a check mark.
class _AccentDot extends StatelessWidget {
  const _AccentDot({
    required this.color,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final Color color;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: label,
      selected: selected,
      button: true,
      child: InkResponse(
        onTap: onTap,
        radius: 24,
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              border: Border.all(
                color: selected ? context.colors.onSurface : Colors.transparent,
                width: 2,
              ),
            ),
            child: selected
                ? Icon(Icons.check_rounded, size: 20, color: OffBeatColors.ink)
                : null,
          ),
        ),
      ),
    );
  }
}

/// A dark key with an ivory symbol, like the buttons on an amplifier: every
/// settings row the same, so the amber stays for what's playing.
class _IconKey extends StatelessWidget {
  const _IconKey(this.icon);

  final IconData icon;

  @override
  Widget build(BuildContext context) => Container(
    width: 32,
    height: 32,
    decoration: BoxDecoration(
      color: context.colors.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(Radii.small),
      border: Border.all(
        color: context.colors.onSurface.withValues(alpha: 0.06),
      ),
    ),
    child: Icon(icon, size: 18, color: context.colors.onSurface),
  );
}

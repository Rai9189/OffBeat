import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../core/app_info.dart';
import '../core/theme.dart';
import '../providers/library_provider.dart';
import '../providers/online_provider.dart';
import '../providers/player_provider.dart';
import '../providers/playlist_provider.dart';
import '../providers/theme_provider.dart';
import '../services/backdrop_photo.dart';
import '../widgets/app_backdrop.dart';
import '../widgets/glass.dart';
import '../widgets/sound_sheet.dart';
import 'library_settings_screen.dart';
import 'playlists_screen.dart';
import '../widgets/toast.dart';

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
                title: 'Look',
                value: look.backdrop == Backdrop.plain
                    ? switch (look.mode) {
                        ThemeMode.dark => 'Dark',
                        ThemeMode.light => 'Light',
                        ThemeMode.system => 'Auto',
                      }
                    : look.backdrop.label,
                onTap: () => open(const AppearanceSettingsScreen()),
              ),
              _CategoryRow(
                icon: Icons.play_circle_rounded,
                title: 'Playback',
                value: fade == Duration.zero
                    ? null
                    : 'Crossfade ${(fade.inMilliseconds / 1000).toStringAsFixed(fade.inMilliseconds % 1000 == 0 ? 0 : 1)} s',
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
                  secondary: const _IconKey(Icons.public_outlined),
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
                onTap: () => open(const AboutScreen()),
              ),
            ],
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

/// Look: what is behind the pages, and the accent color, chosen from
/// pictures of each rather than names.
class AppearanceSettingsScreen extends ConsumerStatefulWidget {
  const AppearanceSettingsScreen({super.key});

  @override
  ConsumerState<AppearanceSettingsScreen> createState() =>
      _AppearanceSettingsScreenState();
}

class _AppearanceSettingsScreenState
    extends ConsumerState<AppearanceSettingsScreen> {
  /// While a photo is being read or blurred.
  bool _busy = false;

  /// The blur slider while dragging; the photo is redone when it's let go.
  double? _blur;

  Future<void> _pickPhoto() async {
    final files = await FilePicker.pickFiles(
      dialogTitle: 'Choose a background photo',
      type: FileType.image,
    );
    if (files.isEmpty) return;
    final look = ref.read(appearanceProvider);
    await _work(() async {
      final bytes = await files.first.xFile.readAsBytes();
      final path = await setBackdropPhoto(bytes, look.blur);
      await ref
          .read(appearanceProvider.notifier)
          .setBackdrop(Backdrop.photo, photoPath: path);
    });
  }

  Future<void> _reblur(double blur) => _work(() async {
    final path = await blurBackdropPhoto(blur);
    await ref
        .read(appearanceProvider.notifier)
        .setBackdrop(Backdrop.photo, blur: blur, photoPath: path);
  });

  Future<void> _work(Future<void> Function() job) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      await job();
    } catch (error) {
      messenger.showSnackBar(toast("Couldn't use this photo: $error"));
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _blur = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final look = ref.watch(appearanceProvider);
    final appearance = ref.read(appearanceProvider.notifier);
    final cover = ref.watch(
      currentSongProvider.select((s) => s.value?.coverPath),
    );
    final colors = context.colors;

    void choose(Backdrop kind) {
      // The first time, Photo asks for one.
      if (kind == Backdrop.photo && look.photoPath == null) {
        _pickPhoto();
      } else {
        appearance.setBackdrop(kind);
      }
    }

    return _SettingsPage(
      title: 'Look',
      busy: _busy,
      children: [
        const _SubHeader('Background'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: LayoutBuilder(
            builder: (context, box) {
              const gap = 10.0;
              final columns = box.maxWidth > 520 ? 7 : 4;
              final width = (box.maxWidth - gap * (columns - 1)) / columns;
              return Wrap(
                spacing: gap,
                runSpacing: 12,
                children: [
                  for (final kind in Backdrop.values)
                    _BackdropTile(
                      width: width,
                      kind: kind,
                      selected: look.backdrop == kind,
                      look: look,
                      coverPath: cover,
                      onTap: _busy ? null : () => choose(kind),
                    ),
                ],
              );
            },
          ),
        ),
        if (look.backdrop.dims) ...[
          const SizedBox(height: 8),
          _SliderRow(
            label: 'Darken',
            value: look.dim,
            max: 0.9,
            onChanged: (dim) => appearance.setBackdrop(look.backdrop, dim: dim),
          ),
        ],
        if (look.backdrop == Backdrop.photo) ...[
          _SliderRow(
            label: 'Blur',
            value: _blur ?? look.blur,
            max: 16,
            divisions: 8,
            onChanged: _busy ? null : (blur) => setState(() => _blur = blur),
            onChangeEnd: _busy ? null : _reblur,
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _busy ? null : _pickPhoto,
                icon: const Icon(Icons.image_outlined),
                label: const Text('Choose another photo'),
              ),
            ),
          ),
        ],
        if (look.backdrop == Backdrop.plain) ...[
          const _SubHeader('Mode'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SegmentedButton<ThemeMode>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: ThemeMode.dark, label: Text('Dark')),
                ButtonSegment(value: ThemeMode.light, label: Text('Light')),
                ButtonSegment(value: ThemeMode.system, label: Text('Auto')),
              ],
              selected: {look.mode},
              onSelectionChanged: (selection) =>
                  appearance.setMode(selection.single),
            ),
          ),
        ],
        SwitchListTile(
          title: const Text('Spin the cover while playing'),
          subtitle: const Text('The round cover in the mini player turns'),
          value: look.spinCover,
          onChanged: appearance.setSpinCover,
        ),
        const _SubHeader('Accent'),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(
            children: [
              // The cover's own color, as one more choice.
              _AccentDot(
                color: colors.surfaceContainerHigh,
                label: 'Accent from the cover',
                selected: look.accentFromCover,
                onTap: () => appearance.setAccentFromCover(true),
                icon: Icons.album_outlined,
              ),
              for (final (i, color) in OffBeatColors.accents.indexed)
                _AccentDot(
                  color: color,
                  label: 'Accent color ${i + 1}',
                  selected:
                      !look.accentFromCover &&
                      look.accent.toARGB32() == color.toARGB32(),
                  onTap: () => appearance.setAccent(color),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          child: Text(
            look.accentFromCover
                ? 'The accent follows the cover of the playing song.'
                : 'Buttons, the playing song and switches use this color.',
            style: TextStyle(color: colors.onSurfaceVariant),
          ),
        ),
      ],
    );
  }
}

/// A background as a small picture of itself, with its name under it.
class _BackdropTile extends StatelessWidget {
  const _BackdropTile({
    required this.width,
    required this.kind,
    required this.selected,
    required this.look,
    required this.coverPath,
    required this.onTap,
  });

  final double width;
  final Backdrop kind;
  final bool selected;
  final Appearance look;
  final String? coverPath;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final empty =
        (kind == Backdrop.photo && look.photoPath == null) ||
        (kind == Backdrop.cover && coverPath == null);
    return Semantics(
      button: true,
      selected: selected,
      label: '${kind.label} background',
      child: GestureDetector(
        onTap: onTap,
        child: SizedBox(
          width: width,
          child: Column(
            children: [
              AnimatedContainer(
                duration: context.motion(const Duration(milliseconds: 150)),
                height: width * 1.4,
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(Radii.medium + 2),
                  border: Border.all(
                    color: selected ? colors.primary : Colors.transparent,
                    width: 2,
                  ),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(Radii.medium - 1),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      BackdropView(
                        kind: kind,
                        dim: kind.dims ? look.dim : 0,
                        photoPath: look.photoPath,
                        coverPath: coverPath,
                      ),
                      if (kind == Backdrop.plain)
                        // Half dark, half light: it follows the mode.
                        Align(
                          alignment: Alignment.bottomCenter,
                          child: FractionallySizedBox(
                            heightFactor: 0.4,
                            widthFactor: 1,
                            child: ColoredBox(color: OffBeatColors.paper),
                          ),
                        ),
                      if (empty)
                        Icon(
                          kind == Backdrop.photo
                              ? Icons.add_photo_alternate_outlined
                              : Icons.album_outlined,
                          color: colors.onSurfaceVariant,
                        ),
                      if (selected)
                        Align(
                          alignment: Alignment.topRight,
                          child: Padding(
                            padding: const EdgeInsets.all(4),
                            child: Icon(
                              Icons.check_circle_rounded,
                              size: 18,
                              color: colors.primary,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                kind.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: selected ? colors.primary : colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A named slider in one row.
class _SliderRow extends StatelessWidget {
  const _SliderRow({
    required this.label,
    required this.value,
    required this.max,
    required this.onChanged,
    this.divisions,
    this.onChangeEnd,
  });

  final String label;
  final double value;
  final double max;
  final int? divisions;
  final ValueChanged<double>? onChanged;
  final ValueChanged<double>? onChangeEnd;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 16, right: 4),
    child: Row(
      children: [
        SizedBox(width: 64, child: Text(label)),
        Expanded(
          child: Slider(
            value: value.clamp(0, max),
            max: max,
            divisions: divisions,
            onChanged: onChanged,
            onChangeEnd: onChangeEnd,
          ),
        ),
      ],
    ),
  );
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

/// Playlists to and from a file, e.g. between the phone and the laptop.
class BackupSettingsScreen extends ConsumerWidget {
  const BackupSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(playlistsProvider).value?.length ?? 0;
    return _SettingsPage(
      title: 'Backup & restore',
      children: [
        SettingsGroup(
          children: [
            ListTile(
              leading: const Icon(Icons.upload_file_outlined),
              title: const Text('Export playlists'),
              subtitle: Text(switch (count) {
                0 => 'No playlists yet',
                1 => '1 playlist to one file',
                _ => '$count playlists to one file',
              }),
              enabled: count > 0,
              onTap: () => exportPlaylists(context, ref),
            ),
            ListTile(
              leading: const Icon(Icons.download_rounded),
              title: const Text('Import playlists'),
              subtitle: const Text('Same names are merged, not doubled'),
              onTap: () => importPlaylists(context, ref),
            ),
          ],
        ),
        const _Footnote(
          'Favorites, play history and settings stay on this device.',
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
          'Version $appVersion',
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
                applicationVersion: appVersion,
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
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(32, 8, 32, 0),
    child: Text(
      text,
      style: Theme.of(context).textTheme.bodySmall
          ?.copyWith(color: context.colors.onSurfaceVariant),
    ),
  );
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
      // The same accent label as SettingsSectionHeader.
      child: Text(
        title,
        style: Theme.of(context).textTheme.labelLarge
            ?.copyWith(color: context.colors.primary),
      ),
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
    this.icon,
  });

  final Color color;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  /// Shown on the swatch when it isn't a plain color (e.g. from the cover).
  final IconData? icon;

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
                ? Icon(
                    Icons.check_rounded,
                    size: 20,
                    color: icon == null
                        ? OffBeatColors.ink
                        : context.colors.primary,
                  )
                : icon == null
                ? null
                : Icon(icon, size: 20, color: context.colors.onSurface),
          ),
        ),
      ),
    );
  }
}

/// A dark key with an ivory symbol, like the buttons on an amplifier: every
/// settings row the same, so the accent stays for what's playing.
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

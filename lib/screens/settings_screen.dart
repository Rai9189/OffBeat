import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../core/app_info.dart';
import '../core/theme.dart';
import '../providers/library_provider.dart';
import '../providers/theme_provider.dart';
import 'library_settings_screen.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(libraryProvider);
    final notifier = ref.read(libraryProvider.notifier);
    final busy = library.isScanning;
    final hiddenCount =
        ref.watch(hiddenFoldersProvider).length +
        ref.watch(hiddenSongsProvider).length;
    final look = ref.watch(appearanceProvider);
    final appearance = ref.read(appearanceProvider.notifier);
    final folderCount = library.folders.length;

    return Scaffold(
      appBar: settingsAppBar('Settings', busy: busy),
      body: ListView(
        children: [
          // First, since it's what people come back here for. Each choice
          // sits above the ones it decides.
          const SettingsSectionHeader('Appearance'),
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
                            selected:
                                look.accent.toARGB32() == color.toARGB32(),
                            onTap: () => appearance.setAccent(color),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SettingsSectionHeader('Library'),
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
          const SettingsSectionHeader('About'),
          SettingsGroup(
            children: [
              ListTile(
                leading: const Icon(Icons.info_outline_rounded),
                title: const Text('About OffBeat'),
                trailing: Text(
                  'Version $appVersion',
                  style: TextStyle(color: context.colors.onSurfaceVariant),
                ),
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

/// The settings top bar, with a thin progress line while scanning.
PreferredSizeWidget settingsAppBar(String title, {required bool busy}) =>
    AppBar(
      title: Text(title),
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

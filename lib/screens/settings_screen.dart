import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:path_provider/path_provider.dart';

import '../core/app_info.dart';
import '../core/layout.dart';
import '../core/theme.dart';
import '../core/utils/friendly_error.dart';
import '../providers/download_provider.dart';
import '../providers/sync_provider.dart';
import '../providers/karaoke_provider.dart';
import '../providers/library_provider.dart';
import '../providers/player_provider.dart';
import '../providers/playlist_provider.dart';
import '../providers/theme_provider.dart';
import '../providers/trash_provider.dart';
import '../providers/update_provider.dart';
import '../services/backdrop_photo.dart';
import '../services/sync.dart';
import '../services/sync_pairing.dart';
import '../widgets/app_backdrop.dart';
import '../widgets/cover_art.dart';
import '../widgets/dialogs.dart';
import '../widgets/glass.dart';
import '../widgets/sound_sheet.dart';
import '../widgets/song_tile.dart';
import '../widgets/update_dialog.dart';
import '../models/song.dart';
import 'library_check_screen.dart';
import 'library_settings_screen.dart';
import 'playlists_screen.dart';
import 'trash_screen.dart';
import '../widgets/toast.dart';

part 'settings/about_settings.dart';
part 'settings/appearance_settings.dart';
part 'settings/settings_pages.dart';
part 'settings/settings_widgets.dart';
part 'settings/sync_settings.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  /// The page shown beside the list on a laptop: Look until one is picked.
  Widget _shown = const AppearanceSettingsScreen();

  @override
  Widget build(BuildContext context) {
    final wide = context.isWideLayout;
    final library = ref.watch(libraryProvider);
    final look = ref.watch(appearanceProvider);
    final fade = ref.watch(fadeProvider).value ?? Duration.zero;
    final reduceBlur = ref.watch(reduceBlurProvider);
    final folders = library.folders.length;
    // A laptop shows the page beside the list (like Windows' own
    // settings); a phone opens it on its own.
    void open(Widget page) => wide
        ? setState(() => _shown = page)
        : Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
    bool shown(Type page) => wide && _shown.runtimeType == page;

    // A short list of what can be set, each opening its own page, with the
    // current choice on the right so most visits end right here.
    final list = Scaffold(
      // The list scrolls under the glass top bar.
      extendBodyBehindAppBar: true,
      appBar: settingsAppBar('Settings', busy: library.isScanning),
      body: ListView(
        children: [
          const SizedBox(height: 8),
          SettingsGroup(
            children: [
              _CategoryRow(
                selected: shown(AppearanceSettingsScreen),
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
                selected: shown(PlaybackSettingsScreen),
                icon: Icons.play_circle_rounded,
                title: 'Playback',
                value: fade == Duration.zero
                    ? null
                    : 'Crossfade ${(fade.inMilliseconds / 1000).toStringAsFixed(fade.inMilliseconds % 1000 == 0 ? 0 : 1)} s',
                onTap: () => open(const PlaybackSettingsScreen()),
              ),
              _CategoryRow(
                selected: shown(LibrarySettingsScreen),
                icon: Icons.library_music_rounded,
                title: 'Library',
                value: '$folders ${folders == 1 ? 'folder' : 'folders'}',
                onTap: () => open(const LibrarySettingsScreen()),
              ),
              _CategoryRow(
                selected: shown(PerformanceSettingsScreen),
                icon: Icons.speed_rounded,
                title: 'Performance & storage',
                value: reduceBlur ? 'Less blur' : null,
                onTap: () => open(const PerformanceSettingsScreen()),
              ),
            ],
          ),
          const SizedBox(height: 16),
          SettingsGroup(
            children: [
              _CategoryRow(
                selected: shown(SyncSettingsScreen),
                icon: Icons.sync_rounded,
                title: Platform.isAndroid
                    ? 'Sync with laptop'
                    : 'Sync with phone',
                onTap: () => open(const SyncSettingsScreen()),
              ),
              _CategoryRow(
                selected: shown(BackupSettingsScreen),
                icon: Icons.settings_backup_restore_rounded,
                title: 'Backup & restore',
                onTap: () => open(const BackupSettingsScreen()),
              ),
              _CategoryRow(
                selected: shown(AboutScreen),
                icon: Icons.info_rounded,
                title: 'About OffBeat',
                value: switch (ref.watch(
                  updateProvider.select((u) => u.newer?.version),
                )) {
                  null => 'Version $appVersionLabel',
                  final newer => '$newer available',
                },
                onTap: () => open(const AboutScreen()),
              ),
            ],
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
    if (!wide) return list;
    return Row(
      children: [
        SizedBox(width: 380, child: list),
        const VerticalDivider(width: 1),
        Expanded(
          child: AnimatedSwitcher(
            duration: context.motion(const Duration(milliseconds: 220)),
            child: KeyedSubtree(
              key: ValueKey(_shown.runtimeType),
              child: _shown,
            ),
          ),
        ),
      ],
    );
  }
}

/// The settings top bar, with a thin progress line while scanning.
PreferredSizeWidget settingsAppBar(String title, {required bool busy}) =>
    AppBar(
      // Lined up with the settings column, which is centred on a big monitor.
      title: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: settingsMaxWidth),
          child: SizedBox(width: double.infinity, child: Text(title)),
        ),
      ),
      backgroundColor: Colors.transparent,
      flexibleSpace: const Glass(),
      bottom: busy
          ? const PreferredSize(
              preferredSize: Size.fromHeight(2),
              child: LinearProgressIndicator(minHeight: 2),
            )
          : null,
    );

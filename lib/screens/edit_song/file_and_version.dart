part of '../edit_song_screen.dart';

/// The File page (name, details) and the Version menu.
extension _FileAndVersion on _EditSongScreenState {
  /// The file name to edit, and what the file is. On the laptop it sits in
  /// the middle on the song's cover, in panels like Edit song's, with the
  /// extension right after the name.
  void _openFile(_Loaded loaded) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (context) {
        final wide = context.isWideLayout;
        final extension = p.extension(_song.path);
        final nameField = TextField(
          controller: _fileName,
          inputFormatters: [
            // Characters a file name can't contain.
            FilteringTextInputFormatter.deny(RegExp(r'[\\/:*?"<>|]')),
          ],
          decoration: wide
              ? InputDecoration(
                  suffixText: extension,
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: const EdgeInsets.symmetric(vertical: 14),
                )
              : InputDecoration(labelText: 'File name', suffixText: extension),
        );
        final details = [
          _detail('Location', p.dirname(_song.path)),
          _detail(
            'Size',
            '${(loaded.size / (1024 * 1024)).toStringAsFixed(1)} MB',
          ),
          if (_song.duration case final duration?)
            _detail('Duration', formatDuration(duration)),
          if (loaded.bitrate case final bitrate?)
            _detail('Bitrate', '${(bitrate / 1000).round()} kbps'),
          if (loaded.sampleRate case final rate?)
            _detail('Sample rate', '${(rate / 1000).toStringAsFixed(1)} kHz'),
          _detail('Format', extension.substring(1).toUpperCase()),
        ];
        return SongPage(
          title: 'File',
          song: _song,
          body: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: wide
                    ? [
                        SettingsGroup(
                          children: [
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                              ),
                              child: Row(
                                children: [
                                  SizedBox(
                                    width: 110,
                                    child: Text(
                                      'File name',
                                      style: TextStyle(
                                        color: context.colors.onSurfaceVariant,
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    child: Semantics(
                                      label: 'File name',
                                      child: nameField,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        SettingsGroup(
                          children: [
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 12,
                              ),
                              child: Column(children: details),
                            ),
                          ],
                        ),
                      ]
                    : [nameField, const SizedBox(height: 16), ...details],
              ),
            ),
          ),
        );
      },
    ),
  );

  /// Versions in a dropdown: None, the common ones, then those written on
  /// other songs under their own heading, so the same version is spelled
  /// the same way. Anything else can be typed in. The current one is ticked.
  Widget _versionMenu() {
    final colors = context.colors;
    final onSongs = [
      for (final song in ref.watch(allSongsProvider).value ?? const <Song>[])
        song.version,
    ];
    final kept = ref.watch(customVersionsProvider);
    final itemStyle = MenuItemButton.styleFrom(
      minimumSize: const Size.fromHeight(48),
      padding: const EdgeInsets.symmetric(horizontal: 16),
    );
    return ListenableBuilder(
      listenable: _version,
      builder: (context, _) {
        final typed = _version.text.trim();
        final current = typed.toLowerCase();
        final yours = yourVersions(
          presets: _versionPresets,
          kept: kept,
          onSongs: onSongs,
          typed: typed,
        );
        DropdownMenuEntry<String> entry(
          String value, {
          bool removable = false,
        }) => DropdownMenuEntry(
          value: value,
          label: value.isEmpty ? 'None' : value,
          style: itemStyle,
          trailingIcon: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (value.toLowerCase() == current)
                Icon(Icons.check_rounded, size: 20, color: colors.primary),
              // Only a version no song has can go: one still on a song
              // would come straight back.
              if (removable)
                IconButton(
                  tooltip: 'Remove from this list',
                  visualDensity: VisualDensity.compact,
                  iconSize: 18,
                  color: colors.onSurfaceVariant,
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () =>
                      ref.read(customVersionsProvider.notifier).show([value]),
                ),
            ],
          ),
        );
        return Semantics(
          label: 'Version',
          child: DropdownMenu<String>(
            controller: _version,
            enabled: _writable,
            expandedInsets: EdgeInsets.zero,
            // Tapping opens the list only; typing is behind Custom…, so the
            // keyboard doesn't cover the choices.
            requestFocusOnTap: false,
            hintText: 'None',
            textAlign: TextAlign.end,
            menuHeight: 360,
            trailingIcon: Icon(
              Icons.expand_more_rounded,
              color: colors.onSurfaceVariant,
            ),
            selectedTrailingIcon: Icon(
              Icons.expand_less_rounded,
              color: colors.onSurfaceVariant,
            ),
            inputDecorationTheme: InputDecorationTheme(
              filled: false,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              contentPadding: const EdgeInsets.symmetric(vertical: 10),
              hintStyle: TextStyle(
                color: colors.onSurface.withValues(alpha: 0.3),
              ),
            ),
            menuStyle: MenuStyle(
              backgroundColor: WidgetStatePropertyAll(
                colors.surfaceContainerHigh,
              ),
              surfaceTintColor: const WidgetStatePropertyAll(
                Colors.transparent,
              ),
              elevation: const WidgetStatePropertyAll(4),
              padding: const WidgetStatePropertyAll(
                EdgeInsets.symmetric(vertical: 6),
              ),
              shape: const WidgetStatePropertyAll(
                RoundedRectangleBorder(
                  borderRadius: BorderRadius.all(Radius.circular(Radii.medium)),
                ),
              ),
            ),
            dropdownMenuEntries: [
              entry(''),
              for (final version in _versionPresets) entry(version),
              if (yours.isNotEmpty) ...[
                // A heading, not a choice.
                DropdownMenuEntry(
                  value: '\u0000library',
                  label: 'Your versions',
                  enabled: false,
                  style: itemStyle,
                  labelWidget: Text(
                    'YOUR VERSIONS',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: colors.onSurfaceVariant,
                      letterSpacing: 1,
                    ),
                  ),
                ),
                for (final v in yours) entry(v.version, removable: v.removable),
              ],
              DropdownMenuEntry(
                value: _customVersion,
                label: 'Custom…',
                style: itemStyle,
                leadingIcon: Icon(
                  Icons.edit_outlined,
                  size: 20,
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
            onSelected: (version) async {
              if (version != _customVersion) {
                _version.text = version ?? '';
                return;
              }
              // The menu has put "Custom…" in the field; put back what
              // was there until a version is typed.
              _version.text = typed;
              final custom = await showNameDialog(
                context,
                title: 'Custom version',
                initialName: typed,
                hint: 'Version',
              );
              if (custom != null) _version.text = custom;
            },
          ),
        );
      },
    );
  }
}

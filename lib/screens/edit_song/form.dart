part of '../edit_song_screen.dart';

/// The tag fields: one column on phones, cover beside them on wide screens.
extension _Form on _EditSongScreenState {
  /// All on one screen: a small head with the cover, the common tags as
  /// rows to type in, rarer ones under More details, and lyrics and file
  /// info as rows that open their own page.
  Widget _form(BuildContext context, _Loaded loaded) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final divider = Divider(
      height: 1,
      indent: 16,
      color: colors.onSurface.withValues(alpha: 0.06),
    );

    final wide = context.isWideLayout;
    // The laptop has room for every tag at once.
    final moreOpen = _moreOpen || wide;
    final groups = <Widget>[
      if (!_writable)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Text(
            "${p.extension(_song.path).substring(1).toUpperCase()} tags "
            "can't be changed here. Lyrics are saved to an .lrc file "
            'beside the song, and the file can still be renamed.',
            style: textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ),
      SettingsGroup(
        children: [
          _row(_title, 'Title'),
          divider,
          _row(_artist, 'Artist'),
          divider,
          if (_keepsFeaturing) ...[
            _row(_featuring, 'Featuring', hint: _featuringHint),
            divider,
          ],
          _row(_album, 'Album'),
          divider,
          _row(_year, 'Year', numeric: true),
          divider,
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
            child: Row(
              children: [
                _label('Version'),
                Expanded(child: _versionMenu()),
              ],
            ),
          ),
        ],
      ),
      const SizedBox(height: 12),
      SettingsGroup(
        children: [
          if (!wide) ...[
            ListTile(
              title: const Text('More details'),
              subtitle: Text(
                'Album artist, genre, track, disc',
                style: TextStyle(color: colors.onSurfaceVariant),
              ),
              trailing: AnimatedRotation(
                turns: _moreOpen ? 0.25 : 0,
                duration: context.motion(const Duration(milliseconds: 150)),
                child: const Icon(Icons.chevron_right_rounded),
              ),
              onTap: () => _toggleMore(),
            ),
            divider,
          ],
          if (moreOpen) ...[
            _row(_albumArtist, 'Album artist'),
            divider,
            _row(_genre, 'Genre'),
            divider,
            _row(_track, 'Track', numeric: true),
            divider,
            _row(_disc, 'Disc', numeric: true),
          ],
          divider,
          ListenableBuilder(
            listenable: _lyrics,
            builder: (context, _) => ListTile(
              title: const Text('Lyrics'),
              subtitle: Text(
                _lyricsSummary(),
                style: TextStyle(color: colors.onSurfaceVariant),
              ),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: _openLyrics,
            ),
          ),
          divider,
          ListenableBuilder(
            listenable: _fileName,
            builder: (context, _) => ListTile(
              title: const Text('File'),
              subtitle: Text(
                [
                  '${_fileName.text}${p.extension(_song.path)}',
                  if (loaded.bitrate case final bitrate?)
                    '${(bitrate / 1000).round()} kbps',
                ].join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: colors.onSurfaceVariant),
              ),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => _openFile(loaded),
            ),
          ),
        ],
      ),
    ];

    if (wide) return _wideForm(context, loaded);

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        // Small head: the cover (tap = Change cover), what's being edited.
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 16),
          child: Row(
            children: [
              _coverBox(64),
              const SizedBox(width: 12),
              Expanded(
                child: ListenableBuilder(
                  listenable: Listenable.merge([_title, _album, _artist]),
                  builder: (context, _) => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _title.text.isEmpty ? _song.title : _title.text,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.titleMedium,
                      ),
                      Text(
                        [
                          _artist.text,
                          _album.text,
                        ].where((t) => t.trim().isNotEmpty).join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (_writable)
                TextButton(
                  onPressed: _changeCover,
                  child: const Text('Change cover'),
                ),
            ],
          ),
        ),
        ...groups,
      ],
    );
  }

  /// The laptop: the cover and what the file is on the left, every tag on
  /// the right, short ones side by side, and a look at the lyrics.
  Widget _wideForm(BuildContext context, _Loaded loaded) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final muted = textTheme.bodyMedium?.copyWith(
      color: colors.onSurfaceVariant,
    );
    final divider = Divider(
      height: 1,
      indent: 16,
      color: colors.onSurface.withValues(alpha: 0.06),
    );
    final duration = _song.duration;
    final facts = [
      [
        p.extension(_song.path).substring(1).toUpperCase(),
        if (loaded.bitrate case final bitrate?)
          '${(bitrate / 1000).round()} kbps',
      ].join(' · '),
      [
        if (duration != null) formatDuration(duration),
        '${(loaded.size / (1024 * 1024)).toStringAsFixed(1)} MB',
      ].join(' · '),
      _song.playCount == 0 ? 'Not played yet' : 'Played ${_song.playCount}×',
      if (_song.addedAt case final added?)
        'Added ${added.day} ${_months[added.month - 1]} ${added.year}',
    ];

    final left = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _coverBox(240),
        if (_writable) ...[
          const SizedBox(height: 12),
          FilledButton.tonalIcon(
            onPressed: _changeCover,
            icon: const Icon(Icons.image_outlined),
            label: const Text('Change cover'),
          ),
        ],
        const SizedBox(height: 20),
        for (final fact in facts)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(fact, style: muted),
          ),
      ],
    );

    final right = Column(
      children: [
        if (!_writable)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Text(
              "${p.extension(_song.path).substring(1).toUpperCase()} tags "
              "can't be changed here. Lyrics are saved to an .lrc file "
              'beside the song, and the file can still be renamed.',
              style: muted,
            ),
          ),
        SettingsGroup(
          children: [
            _row(_title, 'Title'),
            divider,
            _row(_artist, 'Artist'),
            divider,
            if (_keepsFeaturing) ...[
              _row(_featuring, 'Featuring', hint: _featuringHint),
              divider,
            ],
            _row(_album, 'Album'),
            divider,
            _row(_albumArtist, 'Album artist'),
          ],
        ),
        const SizedBox(height: 12),
        SettingsGroup(
          children: [
            // Numbers of a few digits share one line, their names level
            // even when Year shows a problem under it.
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: _cell(_year, 'Year')),
                Expanded(child: _cell(_track, 'Track')),
                Expanded(child: _cell(_disc, 'Disc')),
              ],
            ),
            divider,
            _row(_genre, 'Genre'),
            divider,
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
              child: Row(
                children: [
                  _label('Version'),
                  Expanded(child: _versionMenu()),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        SettingsGroup(
          children: [
            // The first lines, so wrong lyrics show without opening them.
            ListenableBuilder(
              listenable: _lyrics,
              builder: (context, _) {
                final lines = stripLrc(_lyrics.text)
                    .where((line) => line.trim().isNotEmpty)
                    .take(4)
                    .toList();
                return InkWell(
                  onTap: _openLyrics,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 24, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text('Lyrics', style: textTheme.titleSmall),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                _lyricsSummary(),
                                style: textTheme.bodySmall?.copyWith(
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ),
                            const Icon(Icons.chevron_right_rounded),
                          ],
                        ),
                        if (lines.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Text(
                            lines.join('\n'),
                            maxLines: 4,
                            overflow: TextOverflow.ellipsis,
                            style: muted?.copyWith(height: 1.5),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
            divider,
            ListenableBuilder(
              listenable: _fileName,
              builder: (context, _) => ListTile(
                title: const Text('File'),
                subtitle: Text(
                  '${_fileName.text}${p.extension(_song.path)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: colors.onSurfaceVariant),
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => _openFile(loaded),
              ),
            ),
          ],
        ),
      ],
    );

    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 240, child: left),
            const SizedBox(width: 32),
            Expanded(child: right),
          ],
        ),
      ],
    );
  }

  static const _months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  /// A short number tag with its name above it, a third of a line wide.
  Widget _cell(TextEditingController controller, String label) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 10, 16, 2),
    child: Semantics(
      label: label,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: Theme.of(context).textTheme.labelMedium
                ?.copyWith(color: context.colors.onSurfaceVariant),
          ),
          TextField(
            controller: controller,
            readOnly: !_writable,
            keyboardType: TextInputType.number,
            inputFormatters: _digits(controller),
            onChanged: controller == _year ? (_) => _clearYearError() : null,
            decoration: InputDecoration(
              isDense: true,
              errorText: controller == _year ? _yearError : null,
              errorMaxLines: 2,
              hintText: 'Add',
              filled: false,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              // Just the red message: an outline would shift the value.
              errorBorder: InputBorder.none,
              focusedErrorBorder: InputBorder.none,
              contentPadding: const EdgeInsets.symmetric(vertical: 8),
              hintStyle: TextStyle(
                color: context.colors.onSurface.withValues(alpha: 0.3),
              ),
            ),
          ),
        ],
      ),
    ),
  );

  /// The cover; tapping it changes it.
  Widget _coverBox(double size) => Semantics(
    button: true,
    label: 'Change cover',
    child: InkWell(
      onTap: _writable ? _changeCover : null,
      borderRadius: BorderRadius.circular(Radii.small),
      child: SizedBox.square(
        dimension: size,
        child: _cover == null
            ? CoverArt(
                coverPath: null,
                title: _song.title,
                artist: _song.artist,
              )
            : ClipRRect(
                borderRadius: BorderRadius.circular(Radii.small),
                child: Image.memory(_cover!, fit: BoxFit.cover),
              ),
      ),
    ),
  );

  Widget _label(String label) => SizedBox(
    width: 96,
    child: Text(
      label,
      style: TextStyle(color: context.colors.onSurfaceVariant),
    ),
  );

  /// A tag as one row: its name on the left, the value to type on the
  /// right.
  Widget _row(
    TextEditingController controller,
    String label, {
    bool numeric = false,
    String hint = 'Add',
  }) => Padding(
    padding: const EdgeInsets.only(left: 16, right: 16),
    child: Row(
      children: [
        _label(label),
        Expanded(
          // Read out with its name, as the name sits beside it.
          child: Semantics(
            label: label,
            child: TextField(
              controller: controller,
              readOnly: !_writable,
              // On the laptop the value sits right by its name.
              textAlign: context.isWideLayout ? TextAlign.start : TextAlign.end,
              keyboardType: numeric ? TextInputType.number : null,
              inputFormatters: numeric ? _digits(controller) : null,
              onChanged: controller == _year ? (_) => _clearYearError() : null,
              decoration: InputDecoration(
                hintText: hint,
                errorText: controller == _year ? _yearError : null,
                errorMaxLines: 2,
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                errorBorder: InputBorder.none,
                focusedErrorBorder: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(vertical: 14),
                hintStyle: TextStyle(
                  color: context.colors.onSurface.withValues(alpha: 0.3),
                ),
              ),
            ),
          ),
        ),
      ],
    ),
  );

  Widget _detail(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 110,
          child: Text(
            label,
            style: TextStyle(color: context.colors.onSurfaceVariant),
          ),
        ),
        Expanded(child: SelectableText(value)),
      ],
    ),
  );
}

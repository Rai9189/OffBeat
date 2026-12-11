import 'dart:io';
import 'dart:isolate';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../core/layout.dart';
import '../core/theme.dart';
import '../core/utils/lrc_parser.dart';
import '../core/utils/format_duration.dart';
import '../models/song.dart';
import '../providers/library_provider.dart';
import '../providers/song_editor_provider.dart';
import '../services/audio_permission.dart';
import '../services/cover_search.dart';
import '../services/lyrics_loader.dart';
import '../services/romanizer.dart';
import '../services/tag_writer.dart';
import '../widgets/cover_art.dart';
import '../widgets/cover_backdrop.dart';
import '../widgets/glass.dart';
import '../widgets/cover_search_sheet.dart';
import '../widgets/dialogs.dart';
import '../widgets/empty_state.dart';
import '../widgets/loading.dart';
import '../widgets/lyrics_search_sheet.dart';
import '../widgets/song_page.dart';
import 'crop_cover_screen.dart';
import 'add_translation_screen.dart';
import 'sync_lyrics_screen.dart';
import 'settings_screen.dart';
import '../widgets/toast.dart';

/// Edits a song's tags, cover, lyrics and file name. Everything is saved
/// into the file itself, so other music apps see the same.
class EditSongScreen extends ConsumerStatefulWidget {
  const EditSongScreen({super.key, required this.song});

  final Song song;

  static Route<void> route(Song song) =>
      MaterialPageRoute(builder: (_) => EditSongScreen(song: song));

  @override
  ConsumerState<EditSongScreen> createState() => _EditSongScreenState();
}

/// Reads what the edit screen shows from the file at [path], in a
/// background isolate. A top-level function, so the isolate closure can't
/// capture the screen's state (which can't be sent to an isolate).
Future<
  ({SongTags tags, Uint8List? cover, int? bitrate, int? sampleRate, int size})
>
readSongFile(String path) => Isolate.run(() {
  AudioMetadata? audio;
  try {
    audio = readMetadata(File(path));
  } catch (_) {
    // Only the bitrate and sample rate come from here.
  }
  return (
    tags: readTags(path),
    cover: readCover(path),
    bitrate: audio?.bitrate,
    sampleRate: audio?.sampleRate,
    size: File(path).lengthSync(),
  );
});

/// The "Custom…" entry of the version menu; no real version looks like it.
const _customVersion = '\u0000custom';

const _versionPresets = [
  'Remix', 'Live', 'Acoustic', 'Sped up', 'Slowed', 'Cover', //
  'Instrumental', 'Nightcore',
];

bool _isPreset(String version) =>
    _versionPresets.any((p) => p.toLowerCase() == version.toLowerCase());

/// The versions under "Your versions" in the version menu: those [kept]
/// from earlier edits, those written on songs, and the one [typed] now,
/// leaving out the [presets], each once (case ignored), sorted. One can be
/// removed from the list when no song has it.
List<({String version, bool removable})> yourVersions({
  required List<String> presets,
  required Set<String> kept,
  required Iterable<String?> onSongs,
  required String typed,
}) {
  final used = {
    for (final v in onSongs)
      if (v != null && v.trim().isNotEmpty) v.trim().toLowerCase(),
  };
  final seen = {for (final p in presets) p.toLowerCase()};
  final yours = <({String version, bool removable})>[];
  void add(String version, {required bool isKept}) {
    final v = version.trim();
    if (v.isEmpty || !seen.add(v.toLowerCase())) return;
    yours.add((
      version: v,
      removable: isKept && !used.contains(v.toLowerCase()),
    ));
  }

  for (final v in kept) {
    add(v, isKept: true);
  }
  for (final v in onSongs) {
    if (v != null) add(v, isKept: false);
  }
  add(typed, isKept: false);
  return yours..sort(
    (a, b) => a.version.toLowerCase().compareTo(b.version.toLowerCase()),
  );
}

enum _CoverAction { pick, search, remove }

/// What the screen reads from the file before it can be edited.
typedef _Loaded = ({
  SongTags tags,
  Uint8List? cover,
  int? bitrate,
  int? sampleRate,
  int size,
  Lyrics lyrics,
});

class _EditSongScreenState extends ConsumerState<EditSongScreen> {
  final _title = TextEditingController();
  final _version = TextEditingController();

  /// The version the file had when opened, kept for the menu on Save.
  String? _loadedVersion;
  final _artist = TextEditingController();
  final _featuring = TextEditingController();
  final _album = TextEditingController();
  final _albumArtist = TextEditingController();
  final _genre = TextEditingController();
  final _year = TextEditingController();
  final _track = TextEditingController();
  final _disc = TextEditingController();
  final _fileName = TextEditingController();
  final _lyrics = TextEditingController();

  late Future<_Loaded> _loading = _load();
  Lyrics _loadedLyrics = Lyrics.none;
  Uint8List? _cover;
  CoverChange? _coverChange;
  bool _saving = false;

  /// Save stays off until the file was read, so it can't wipe the tags.
  bool _ready = false;

  late final _controllers = [
    _title, _version, _artist, _featuring, _album, _albumArtist, _genre, //
    _year, _track, _disc, _fileName, _lyrics,
  ];

  /// The fields as read from the file, to tell whether anything changed.
  List<String> _original = const [];

  List<String> get _texts => [for (final c in _controllers) c.text];

  bool get _changed => _coverChange != null || !listEquals(_texts, _original);

  Song get _song => widget.song;

  /// MP3, FLAC, M4A and WAV; Ogg and Opus show their tags read only.
  bool get _writable => canWriteTags(_song.path);

  /// Files that keep who sings along ("ft."): MP3 and WAV in their ID3 tag,
  /// M4A in a free-form item. FLAC can't yet.
  bool get _keepsFeaturing => const {
    '.mp3',
    '.wav',
    '.m4a',
    '.mp4',
  }.contains(p.extension(_song.path).toLowerCase());

  static const _featuringHint = 'Who sings along, e.g. Pitbull';

  @override
  void dispose() {
    for (final controller in _controllers) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<_Loaded> _load() async {
    // Ask first: some files (e.g. from other apps' folders) can't even be
    // read without "All files access".
    if (!await requestWriteAccess()) throw const WriteAccessDenied();
    final path = _song.path;
    final lyrics = await loadLyrics(path);
    final file = await readSongFile(path);
    final loaded = (
      tags: file.tags,
      cover: file.cover,
      bitrate: file.bitrate,
      sampleRate: file.sampleRate,
      size: file.size,
      lyrics: lyrics,
    );

    final tags = loaded.tags;
    // Files without an ID3v2 tag: start from what the library shows.
    _title.text = tags.title ?? _song.title;
    _version.text = tags.version ?? '';
    _loadedVersion = tags.version;
    _artist.text =
        tags.artist ?? (_song.artist == Song.unknownArtist ? '' : _song.artist);
    _featuring.text = tags.featuring ?? '';
    _album.text = tags.album ?? _song.album ?? '';
    _albumArtist.text = tags.albumArtist ?? '';
    _genre.text = tags.genre ?? '';
    _year.text = tags.year?.toString() ?? '';
    _track.text = tags.track?.toString() ?? '';
    _disc.text = tags.disc?.toString() ?? '';
    _fileName.text = p.basenameWithoutExtension(path);
    _lyrics.text = lyrics.text;
    _loadedLyrics = lyrics;
    _cover = loaded.cover;
    _original = _texts;
    // The Save button sits outside the FutureBuilder, so rebuild for it.
    if (mounted) setState(() => _ready = true);
    return loaded;
  }

  Future<void> _pickCover() async {
    final files = await FilePicker.pickFiles(
      dialogTitle: 'Choose a cover image',
      type: FileType.image,
    );
    if (files.isEmpty) return;
    await _crop(await files.first.xFile.readAsBytes());
  }

  /// Lets the user pick the square part of [image], then uses it.
  Future<void> _crop(Uint8List image) async {
    if (!mounted) return;
    final cover = await Navigator.of(context)
        .push(CropCoverScreen.route(image));
    if (cover == null) return;
    setState(() {
      _cover = cover;
      _coverChange = CoverChange.image(cover, 'image/jpeg');
    });
  }

  /// One place for all cover actions; Remove only when there is a cover.
  Future<void> _changeCover() async {
    final action = await showGlassSheet<_CoverAction>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SheetTitle('Change cover'),
            ListTile(
              leading: const Icon(Icons.image_outlined),
              title: Text(
                Platform.isAndroid
                    ? 'Choose from gallery'
                    : 'Choose image file',
              ),
              onTap: () => Navigator.of(context).pop(_CoverAction.pick),
            ),
            ListTile(
              leading: const Icon(Icons.travel_explore_rounded),
              title: const Text('Search online'),
              onTap: () => Navigator.of(context).pop(_CoverAction.search),
            ),
            if (_cover != null)
              ListTile(
                leading: const Icon(Icons.delete_outline_rounded),
                iconColor: context.colors.error,
                textColor: context.colors.error,
                title: const Text('Remove cover'),
                onTap: () => Navigator.of(context).pop(_CoverAction.remove),
              ),
          ],
        ),
      ),
    );
    switch (action) {
      case _CoverAction.pick:
        await _pickCover();
      case _CoverAction.search:
        await _searchCover();
      case _CoverAction.remove:
        _removeCover();
      case null:
    }
  }

  void _removeCover() => setState(() {
    _cover = null;
    _coverChange = const CoverChange.remove();
  });

  /// Finds a cover online (iTunes, or Google Images in the app).
  Future<void> _searchCover() async {
    final query = searchQuery(_artist.text, _title.text);
    final bytes = await showCoverSearch(context, query);
    if (bytes != null) await _crop(bytes);
  }

  /// Finds lyrics online (LRCLIB, or Google in the app).
  Future<void> _searchLyrics() async {
    final query = searchQuery(_artist.text, _title.text);
    final old = _lyrics.text;
    final picked = await showLyricsSearch(
      context,
      query,
      songDuration: _song.duration,
      // Romaji lyrics: look for them in the song's own script.
      original: looksLikeRomaji(stripLrc(old)),
    );
    if (picked == null || !mounted) return;
    // A translation already added comes along when it fits.
    final change = await replaceLyrics(context, old: old, picked: picked);
    if (change != null) _lyrics.text = change.text;
  }

  /// Digits only; a year at most 4 of them, so 99999 can't be typed.
  List<TextInputFormatter> _digits(TextEditingController controller) => [
    FilteringTextInputFormatter.digitsOnly,
    if (controller == _year) LengthLimitingTextInputFormatter(4),
  ];

  Future<void> _save() async {
    // A second click before the button greys out would save again and
    // report the clash as a failure.
    if (_saving) return;
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    String? text(TextEditingController c) =>
        c.text.trim().isEmpty ? null : c.text.trim();
    // 0 means none, as in the file: a year, track or disc can't be 0.
    int? number(TextEditingController c) => switch (int.tryParse(c.text)) {
      0 => null,
      final n => n,
    };

    final fileName = _fileName.text.trim();
    setState(() => _saving = true);
    try {
      await ref
          .read(songEditorProvider)
          .save(
            _song,
            SongTags(
              title: text(_title),
              version: text(_version),
              artist: text(_artist),
              featuring: _keepsFeaturing ? text(_featuring) : null,
              album: text(_album),
              albumArtist: text(_albumArtist),
              genre: text(_genre),
              year: number(_year),
              track: number(_track),
              disc: number(_disc),
              lyrics: text(_lyrics),
            ),
            cover: _coverChange,
            fileName: fileName.isEmpty ? null : fileName,
            lrcPath: _loadedLyrics.lrcPath,
          );
      // Both the new version and the one it replaced stay in the menu, so a
      // version changed by mistake can be picked again instead of retyped.
      await ref.read(customVersionsProvider.notifier).hide([
        for (final v in [_loadedVersion, text(_version)])
          if (v != null && !_isPreset(v)) v,
      ]);
      // Covers keep their file name, so drop the old picture from memory.
      PaintingBinding.instance.imageCache.clear();
      messenger.showSnackBar(toast('Saved'));
      navigator.pop();
    } catch (error) {
      debugPrint('Save failed: $error');
      messenger.showSnackBar(
        error is WriteAccessDenied
            ? toast(
                'OffBeat needs "All files access"',
                actionLabel: 'Allow',
                onAction: _save,
              )
            : error is UnsupportedError
            ? toast(error.message ?? "Couldn't save.")
            : toast("Couldn't save. The file may be in use or read-only."),
      );
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Back with unsaved edits asks first, so a stray swipe can't lose them.
  Future<void> _leave() async {
    final navigator = Navigator.of(context);
    if (!_changed ||
        await showConfirmDialog(
          context,
          title: 'Discard changes?',
          message: "Your edits to this song won't be saved.",
          confirmLabel: 'Discard',
        )) {
      navigator.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_saving) _leave();
      },
      child: _scaffold(context),
    );
  }

  Widget _scaffold(BuildContext context) {
    final wide = context.isWideLayout;
    return Scaffold(
      // On the laptop the song's blurred cover fills the page behind it.
      extendBodyBehindAppBar: wide,
      appBar: AppBar(
        backgroundColor: wide ? Colors.transparent : null,
        title: const Text('Edit song'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilledButton(
              onPressed: _saving || !_ready ? null : _save,
              child: _saving
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Save'),
            ),
          ),
        ],
      ),
      body: FutureBuilder(
        future: _loading,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return _LoadError(
              error: snapshot.error!,
              onRetry: () => setState(() => _loading = _load()),
            );
          }
          final loaded = snapshot.data;
          if (loaded == null) {
            return const DelayedSpinner();
          }
          // In the middle of a wide window, so the cover and the fields stay
          // together instead of spread apart.
          final form = Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: context.isWideLayout ? 960 : settingsMaxWidth + 32,
              ),
              child: _form(context, loaded),
            ),
          );
          if (!wide) return form;
          return Stack(
            children: [
              Positioned.fill(child: CoverBackdrop(coverPath: _song.coverPath)),
              // Below the see-through top bar.
              Padding(
                padding: EdgeInsets.only(
                  top: MediaQuery.paddingOf(context).top + kToolbarHeight,
                ),
                child: form,
              ),
            ],
          );
        },
      ),
    );
  }

  /// Shows "Album artist, genre, track, disc" under More details.
  bool _moreOpen = false;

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
              onTap: () => setState(() => _moreOpen = !_moreOpen),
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
            // Numbers of a few digits share one line.
            Row(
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
            decoration: InputDecoration(
              isDense: true,
              hintText: 'Add',
              filled: false,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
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

  /// "Synced · 42 lines", "Plain · 12 lines" or "None".
  String _lyricsSummary() {
    final lines = [
      for (final line in _lyrics.text.split('\n'))
        if (line.trim().isNotEmpty) line,
    ];
    if (lines.isEmpty) return 'None, tap to add or search';
    final synced = lines.any(_lrcTime.hasMatch);
    final count = '${lines.length} ${lines.length == 1 ? 'line' : 'lines'}';
    return '${synced ? 'Synced' : 'Plain'} · $count';
  }

  static final _lrcTime = RegExp(r'^\s*\[\d+:\d+');

  /// Lyrics get a page of their own, with room to read and type.
  void _openLyrics() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (context) => SongPage(
        title: 'Lyrics',
        song: _song,
        actions: [
          TextButton.icon(
            onPressed: _searchLyrics,
            icon: const Icon(Icons.manage_search_rounded),
            label: const Text('Search'),
          ),
          const SizedBox(width: 8),
        ],
        // Keeps the buttons above Android's back/home bar.
        body: SafeArea(
          top: false,
          // A readable column on the laptop, not the whole window.
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 820),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: Column(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _lyrics,
                        expands: true,
                        maxLines: null,
                        textAlignVertical: TextAlignVertical.top,
                        decoration: InputDecoration(
                          hintText: 'Paste or type the lyrics',
                          helperText: _loadedLyrics.lrcPath == null
                              ? 'Saved inside the song file. To add a translation, '
                                    'give it the same time as its line.'
                              : 'Saved to ${p.basename(_loadedLyrics.lrcPath!)}',
                          helperMaxLines: 2,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    // Sync, and once synced, nudge all lines when they run early
                    // or late.
                    ListenableBuilder(
                      listenable: _lyrics,
                      builder: (context, _) {
                        final synced = parseLrc(_lyrics.text).isNotEmpty;
                        void shift(int millis) => _lyrics.text = shiftLrc(
                          _lyrics.text,
                          Duration(milliseconds: millis),
                        );
                        final sync = FilledButton.tonalIcon(
                          onPressed: _lyrics.text.trim().isEmpty
                              ? null
                              : _syncLyrics,
                          icon: const Icon(Icons.timer_outlined),
                          label: Text(synced ? 'Sync again' : 'Sync lyrics'),
                        );
                        return Row(
                          spacing: 4,
                          children: [
                            // A full-width button on the phone; its own size on
                            // the laptop, where full width is too far to scan.
                            if (context.isWideLayout)
                              sync
                            else
                              Expanded(child: sync),
                            const SizedBox(width: 8),
                            IconButton.outlined(
                              tooltip: 'Add translation',
                              icon: const Icon(Icons.translate_rounded),
                              onPressed: _lyrics.text.trim().isEmpty
                                  ? null
                                  : _addTranslation,
                            ),
                            if (synced) ...[
                              Tooltip(
                                message: 'All lines 0.5 s earlier',
                                child: OutlinedButton(
                                  onPressed: () => shift(-500),
                                  child: const Text('−0.5s'),
                                ),
                              ),
                              Tooltip(
                                message: 'All lines 0.5 s later',
                                child: OutlinedButton(
                                  onPressed: () => shift(500),
                                  child: const Text('+0.5s'),
                                ),
                              ),
                            ],
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  /// Opens the tap-to-sync page; its result replaces the lyrics.
  Future<void> _syncLyrics() async {
    final lrc = await Navigator.of(context).push(
      SyncLyricsScreen.route(_song, _lyrics.text, alternating: _alternating),
    );
    if (lrc != null) _lyrics.text = lrc;
  }

  /// Plain lyrics alternate with a translation added here, so syncing
  /// starts with each pair as one line.
  // ponytail: only remembered until the editor closes; detect alternating
  // lyrics if people sync them in a later visit.
  bool _alternating = false;

  Future<void> _addTranslation() async {
    final lyrics = await Navigator.of(context)
        .push(AddTranslationScreen.route(_lyrics.text, song: _song));
    if (lyrics == null) return;
    _alternating = parseLrc(lyrics).isEmpty;
    _lyrics.text = lyrics;
  }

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
              decoration: InputDecoration(
                hintText: hint,
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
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

/// Why the song couldn't be opened, in words for people: no permission
/// (with a button that asks for it) or an unreadable file. The technical
/// error stays behind "Show details".
class _LoadError extends StatefulWidget {
  const _LoadError({required this.error, required this.onRetry});

  final Object error;

  /// Loads again, which asks for the permission first.
  final VoidCallback onRetry;

  @override
  State<_LoadError> createState() => _LoadErrorState();
}

class _LoadErrorState extends State<_LoadError> {
  bool _details = false;

  @override
  Widget build(BuildContext context) {
    if (widget.error is WriteAccessDenied) {
      return EmptyState(
        icon: Icons.lock_outline_rounded,
        title: "OffBeat can't change files yet",
        hint: 'Allow "All files access" so tags and covers can be saved.',
        action: FilledButton(
          onPressed: widget.onRetry,
          child: const Text('Allow access'),
        ),
      );
    }
    return EmptyState(
      icon: Icons.error_outline_rounded,
      title: "Couldn't read this file",
      hint: 'It may have been moved, deleted, or be damaged.',
      action: Column(
        children: [
          FilledButton.tonal(
            onPressed: widget.onRetry,
            child: const Text('Try again'),
          ),
          TextButton(
            onPressed: () => setState(() => _details = !_details),
            child: Text(_details ? 'Hide details' : 'Show details'),
          ),
          if (_details)
            SelectableText(
              '${widget.error}',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: context.colors.onSurfaceVariant),
            ),
        ],
      ),
    );
  }
}

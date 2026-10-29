import 'dart:io';
import 'dart:isolate';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../core/theme.dart';
import '../core/utils/format_duration.dart';
import '../models/song.dart';
import '../providers/library_provider.dart';
import '../providers/song_editor_provider.dart';
import '../services/audio_permission.dart';
import '../services/cover_search.dart';
import '../services/lyrics_loader.dart';
import '../services/tag_writer.dart';
import '../widgets/cover_art.dart';
import '../widgets/cover_search_sheet.dart';
import '../widgets/dialogs.dart';
import '../widgets/lyrics_search_sheet.dart';
import 'crop_cover_screen.dart';
import 'settings_screen.dart';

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

const _versionPresets = [
  'Remix', 'Live', 'Acoustic', 'Sped up', 'Slowed', 'Cover', //
  'Instrumental', 'Nightcore',
];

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
  final _artist = TextEditingController();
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
    _title, _version, _artist, _album, _albumArtist, _genre, //
    _year, _track, _disc, _fileName, _lyrics,
  ];

  /// The fields as read from the file, to tell whether anything changed.
  List<String> _original = const [];

  List<String> get _texts => [for (final c in _controllers) c.text];

  bool get _changed => _coverChange != null || !listEquals(_texts, _original);

  Song get _song => widget.song;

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
    _artist.text =
        tags.artist ?? (_song.artist == Song.unknownArtist ? '' : _song.artist);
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
    final action = await showModalBottomSheet<_CoverAction>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SheetTitle('Change cover'),
            ListTile(
              leading: const Icon(Icons.image_rounded),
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
    final lyrics = await showLyricsSearch(
      context,
      query,
      songDuration: _song.duration,
    );
    if (lyrics != null) _lyrics.text = lyrics;
  }

  Future<void> _save() async {
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    String? text(TextEditingController c) =>
        c.text.trim().isEmpty ? null : c.text.trim();
    int? number(TextEditingController c) => int.tryParse(c.text.trim());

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
      // Covers keep their file name, so drop the old picture from memory.
      PaintingBinding.instance.imageCache.clear();
      messenger.showSnackBar(const SnackBar(content: Text('Saved')));
      navigator.pop();
    } catch (error) {
      messenger.showSnackBar(SnackBar(content: Text("Couldn't save: $error")));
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
    return Scaffold(
      appBar: AppBar(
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
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      snapshot.error is WriteAccessDenied
                          ? '${snapshot.error}.'
                          : "Couldn't read this file: ${snapshot.error}",
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: () => setState(() => _loading = _load()),
                      child: const Text('Try again'),
                    ),
                  ],
                ),
              ),
            );
          }
          final loaded = snapshot.data;
          if (loaded == null) {
            return const Center(child: CircularProgressIndicator());
          }
          return _form(context, loaded);
        },
      ),
    );
  }

  Widget _form(BuildContext context, _Loaded loaded) {
    const gap = SizedBox(height: 12);
    final theme = Theme.of(context);

    // Fields on the cards take the page color, so they stand out from the
    // card instead of blending into it.
    return Theme(
      data: theme.copyWith(
        inputDecorationTheme: theme.inputDecorationTheme.copyWith(
          fillColor: context.colors.surface,
        ),
      ),
      child: ListView(
        padding: const EdgeInsets.symmetric(vertical: 16),
        children: [
          Center(
            // Tapping the cover does the same as Change cover.
            child: Semantics(
              button: true,
              label: 'Change cover',
              child: InkWell(
                onTap: _changeCover,
                borderRadius: BorderRadius.circular(Radii.medium),
                child: SizedBox.square(
                  dimension: 180,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (_cover == null)
                        const CoverArt(
                          coverPath: null,
                          borderRadius: Radii.medium,
                        )
                      else
                        ClipRRect(
                          borderRadius: BorderRadius.circular(Radii.medium),
                          child: Image.memory(_cover!, fit: BoxFit.cover),
                        ),
                      Positioned(
                        right: 8,
                        bottom: 8,
                        child: CircleAvatar(
                          radius: 16,
                          backgroundColor: context.colors.surface,
                          foregroundColor: context.colors.onSurface,
                          child: const Icon(Icons.edit_rounded, size: 18),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Center(
            child: TextButton.icon(
              onPressed: _changeCover,
              icon: const Icon(Icons.edit_rounded),
              label: const Text('Change cover'),
            ),
          ),
          const SettingsSectionHeader('Song'),
          _card([
            _field(_title, 'Title'),
            gap,
            _field(_version, 'Version'),
            const SizedBox(height: 8),
            _versionChoices(),
            gap,
            _field(_artist, 'Artist'),
            gap,
            _field(_album, 'Album'),
            gap,
            _field(_albumArtist, 'Album artist'),
            gap,
            _field(_genre, 'Genre'),
            gap,
            Row(
              children: [
                Expanded(child: _field(_year, 'Year', numeric: true)),
                const SizedBox(width: 12),
                Expanded(child: _field(_track, 'Track', numeric: true)),
                const SizedBox(width: 12),
                Expanded(child: _field(_disc, 'Disc', numeric: true)),
              ],
            ),
          ]),
          const SettingsSectionHeader('Lyrics'),
          _card([
            TextField(
              controller: _lyrics,
              minLines: 4,
              maxLines: 12,
              decoration: InputDecoration(
                helperText: _loadedLyrics.lrcPath == null
                    ? 'Saved inside the song file. Plain text or LRC '
                          '([01:23.45] Words) for synced lyrics.'
                    : 'Saved to ${p.basename(_loadedLyrics.lrcPath!)}',
                helperMaxLines: 2,
              ),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _searchLyrics,
                icon: const Icon(Icons.manage_search_rounded),
                label: const Text('Search lyrics'),
              ),
            ),
          ]),
          const SettingsSectionHeader('File'),
          _card([
            _field(
              _fileName,
              'File name',
              suffix: p.extension(_song.path),
              // Characters a file name can't contain.
              formatters: [
                FilteringTextInputFormatter.deny(RegExp(r'[\\/:*?"<>|]')),
              ],
            ),
            const SizedBox(height: 16),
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
            _detail(
              'Format',
              p.extension(_song.path).substring(1).toUpperCase(),
            ),
          ]),
        ],
      ),
    );
  }

  /// One-tap versions: the common ones, then those written on other songs,
  /// so the same version is always spelled the same way.
  Widget _versionChoices() {
    final used = [
      for (final song in ref.watch(allSongsProvider).value ?? const <Song>[])
        ?song.version,
    ]..sort();
    final seen = <String>{};
    final choices = [
      for (final version in [..._versionPresets, ...used])
        if (seen.add(version.toLowerCase())) version,
    ];
    return ListenableBuilder(
      listenable: _version,
      builder: (context, _) => Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final version in choices)
            ChoiceChip(
              label: Text(version),
              selected: _version.text.trim() == version,
              onSelected: (on) => _version.text = on ? version : '',
            ),
        ],
      ),
    );
  }

  /// One card of the form, with room around the fields.
  Widget _card(List<Widget> children) => SettingsGroup(
    children: [
      Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: children,
        ),
      ),
    ],
  );

  Widget _field(
    TextEditingController controller,
    String label, {
    bool numeric = false,
    List<TextInputFormatter>? formatters,
    String? suffix,
  }) => _labeled(
    label,
    TextField(
      controller: controller,
      keyboardType: numeric ? TextInputType.number : null,
      inputFormatters: numeric
          ? [FilteringTextInputFormatter.digitsOnly]
          : formatters,
      decoration: InputDecoration(suffixText: suffix),
    ),
  );

  /// [label] above [field], so it stays put and readable while typing.
  Widget _labeled(String label, Widget field) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.only(left: 4, bottom: 6),
        child: Text(
          label,
          style: Theme.of(context).textTheme.labelLarge
              ?.copyWith(color: context.colors.onSurfaceVariant),
        ),
      ),
      field,
    ],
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

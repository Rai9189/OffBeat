import 'dart:async';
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
import '../providers/lyrics_script_provider.dart';
import '../providers/song_editor_provider.dart';
import '../services/audio_permission.dart';
import '../services/cover_search.dart';
import '../services/lyrics_loader.dart';
import '../services/romanizer.dart';
import '../services/sort_lines.dart';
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
import 'sort_lines_screen.dart';
import 'sync_lyrics_screen.dart';
import 'settings_screen.dart';
import '../widgets/toast.dart';

part 'edit_song/form.dart';
part 'edit_song/lyrics_rows.dart';
part 'edit_song/file_and_version.dart';
part 'edit_song/load_error.dart';

/// What's wrong with a typed year, or null when it's fine. Empty is fine
/// (no year). Otherwise 4 digits from 1000 to next year, so "0042" or a
/// slip of the finger doesn't end up as the song's year.
String? yearProblem(String text, {DateTime? now}) {
  final typed = text.trim();
  if (typed.isEmpty) return null;
  final year = int.tryParse(typed);
  // 0 means none, as in the file.
  if (year == 0) return null;
  final latest = (now ?? DateTime.now()).year + 1;
  if (typed.length != 4 || year == null || year < 1000 || year > latest) {
    return 'Use a 4-digit year, like 2024';
  }
  return null;
}

/// Edits a song's tags, cover, lyrics and file name. Everything is saved
/// into the file itself, so other music apps see the same.
class EditSongScreen extends ConsumerStatefulWidget {
  const EditSongScreen({
    super.key,
    required this.song,
    this.openLyrics = false,
  });

  final Song song;

  /// Goes straight on to the Lyrics page once the file is read (Paste my
  /// own, from a song without lyrics).
  final bool openLyrics;

  static Route<void> route(Song song, {bool openLyrics = false}) =>
      MaterialPageRoute(
        builder: (_) => EditSongScreen(song: song, openLyrics: openLyrics),
      );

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

const _featuringHint = 'Who sings along, e.g. Pitbull';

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

  /// Romaji split off the lyrics (the Split card), kept for the song on
  /// Save: Discard drops them with the rest of the edits.
  Map<String, String>? _pendingRomaji;

  /// Save stays off until the file was read, so it can't wipe the tags.
  bool _ready = false;

  /// [EditSongScreen.openLyrics] done: a retried read doesn't open it again.
  bool _openedLyrics = false;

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
    if (widget.openLyrics && !_openedLyrics && mounted) {
      _openedLyrics = true;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        await _openLyrics();
        // Back from there goes back to the player, unless lyrics were
        // typed: then this page stays, with Save.
        if (mounted && !_changed) Navigator.of(context).pop();
      });
    }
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

  /// Shown under Year when Save found it wrong; cleared once it's edited.
  String? _yearError;

  void _clearYearError() {
    if (_yearError != null) setState(() => _yearError = null);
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
    final yearError = yearProblem(_year.text);
    if (yearError != null) {
      setState(() => _yearError = yearError);
      // In place of the last one: Save clicked again and again mustn't
      // queue the same message for minutes.
      showToast(messenger, 'Check the year');
      return;
    }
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
      // Before the file is saved: a rename then takes them along.
      if (_pendingRomaji case final romaji?) {
        await ref.read(romajiFixesProvider(_song.path).notifier).setAll(romaji);
      }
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

  /// Plain lyrics alternate with a translation added here, so syncing
  /// starts with each pair as one line.
  // ponytail: only remembered until the editor closes; detect alternating
  // lyrics if people sync them in a later visit.
  bool _alternating = false;

  void _toggleMore() => setState(() => _moreOpen = !_moreOpen);
}

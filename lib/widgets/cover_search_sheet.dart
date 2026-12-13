import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/theme.dart';
import '../core/utils/friendly_error.dart';
import 'dialogs.dart';
import 'empty_state.dart';
import 'glass.dart';
import 'loading.dart';
import 'sheet_search.dart';
import '../screens/google_images_screen.dart';
import '../services/audio_permission.dart';
import '../services/cover_search.dart';
import '../services/pasted_picture.dart';
import 'picture_size_note.dart';
import 'toast.dart';

/// Searches covers online and returns the picked image, or null.
Future<Uint8List?> showCoverSearch(BuildContext context, String query) =>
    showGlassSheet<Uint8List>(
      context: context,
      builder: (_) => SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.85,
        child: _CoverSearch(initialQuery: query),
      ),
    );

class _CoverSearch extends StatefulWidget {
  const _CoverSearch({required this.initialQuery});

  final String initialQuery;

  @override
  State<_CoverSearch> createState() => _CoverSearchState();
}

class _CoverSearchState extends State<_CoverSearch> {
  late final _query = TextEditingController(text: widget.initialQuery);
  late Future<List<CoverResult>> _results = searchCovers(widget.initialQuery);

  /// The cover being downloaded after a tap.
  String? _downloading;

  /// On the laptop, a picture copied in the browser can be pasted.
  static final _canPaste = Platform.isWindows;

  bool _pasting = false;

  @override
  void initState() {
    super.initState();
    if (_canPaste) HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    if (_canPaste) HardwareKeyboard.instance.removeHandler(_onKey);
    _query.dispose();
    super.dispose();
  }

  /// Ctrl+V pastes a picture, unless the search field is being typed in.
  bool _onKey(KeyEvent event) {
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.keyV ||
        !HardwareKeyboard.instance.isControlPressed) {
      return false;
    }
    final typing = FocusManager.instance.primaryFocus?.context
        ?.findAncestorStateOfType<EditableTextState>();
    if (typing != null) return false;
    _paste();
    return true;
  }

  Future<void> _paste() async {
    if (_pasting) return;
    setState(() => _pasting = true);
    try {
      final bytes = await pastedPicture();
      if (!mounted) return;
      final use = await showDialog<bool>(
        context: context,
        builder: (context) => GlassAlert(
          title: 'Use this picture?',
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(Radii.small),
                child: Image.memory(
                  bytes,
                  height: 240,
                  errorBuilder: (_, _, _) =>
                      const Text("This picture can't be opened."),
                ),
              ),
              PictureSizeNote(
                image: MemoryImage(bytes),
                hint:
                    'This may be the small preview. In the browser, open '
                    'the picture full size, copy it again, then paste.',
              ),
            ],
          ),
          actions: [
            GlassAlertAction(
              'Use as cover',
              bold: true,
              onTap: () => Navigator.of(context).pop(true),
            ),
            GlassAlertAction(
              'Cancel',
              onTap: () => Navigator.of(context).pop(false),
            ),
          ],
        ),
      );
      if (use == true && mounted) Navigator.of(context).pop(bytes);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        toast(
          error is PasteException
              ? error.message
              : failureMessage("Couldn't paste the picture.", error),
        ),
      );
    } finally {
      if (mounted) setState(() => _pasting = false);
    }
  }

  void _search() => setState(() => _results = searchCovers(_query.text));

  Future<void> _pick(CoverResult cover) async {
    setState(() => _downloading = cover.full);
    try {
      final bytes = await downloadBytes(cover.full);
      if (mounted) Navigator.of(context).pop(bytes);
    } catch (error) {
      if (!mounted) return;
      setState(() => _downloading = null);
      ScaffoldMessenger.of(context).showSnackBar(
        toast(failureMessage("Couldn't download the cover.", error)),
      );
    }
  }

  Future<void> _openGoogle() async {
    final query = '${_query.text} cover';
    // The in-app browser only exists on Android; elsewhere use the browser.
    if (!Platform.isAndroid) {
      await openUrl(
        'https://www.google.com/search?tbm=isch&q='
        '${Uri.encodeQueryComponent(query)}',
      );
      return;
    }
    final bytes = await Navigator.of(context)
        .push(GoogleImagesScreen.route(query));
    if (bytes != null && mounted) Navigator.of(context).pop(bytes);
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Column(
      children: [
        SheetSearchField(controller: _query, onSearch: _search),
        Expanded(
          child: FutureBuilder(
            future: _results,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const _CoverSkeleton();
              }
              if (snapshot.hasError) {
                return EmptyState(
                  icon: Icons.wifi_off_outlined,
                  title: "Couldn't search",
                  hint: 'Check your internet connection.',
                  action: FilledButton.tonal(
                    onPressed: _search,
                    child: const Text('Try again'),
                  ),
                );
              }
              final covers = snapshot.data!;
              if (covers.isEmpty) {
                return const EmptyState(
                  icon: Icons.image_not_supported_outlined,
                  title: 'No covers found',
                  hint: 'Try other words, or look on Google Images.',
                );
              }
              return GridView.builder(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 160,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 8,
                  // Room for two lines of artist and album under the cover.
                  childAspectRatio: 0.72,
                ),
                itemCount: covers.length,
                itemBuilder: (context, index) {
                  final cover = covers[index];
                  return InkWell(
                    borderRadius: BorderRadius.circular(Radii.small),
                    onTap: _downloading == null ? () => _pick(cover) : null,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AspectRatio(
                          aspectRatio: 1,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(
                                  Radii.small,
                                ),
                                child: Image.network(
                                  cover.thumbnail,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, _, _) => ColoredBox(
                                    color: context.colors.surfaceContainer,
                                  ),
                                ),
                              ),
                              if (_downloading == cover.full)
                                const Center(
                                  child: CircularProgressIndicator(),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 4),
                        Expanded(
                          child: Text(
                            cover.label,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: textTheme.labelSmall?.copyWith(
                              color: context.colors.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              );
            },
          ),
        ),
        if (_canPaste)
          _PasteRow(pasting: _pasting, onGoogle: _openGoogle, onPaste: _paste)
        else
          GooglePill(label: 'Google Images', onPressed: _openGoogle),
      ],
    );
  }
}

/// The laptop's way to Google: look there in the browser, copy a picture,
/// paste it here.
class _PasteRow extends StatelessWidget {
  const _PasteRow({
    required this.pasting,
    required this.onGoogle,
    required this.onPaste,
  });

  final bool pasting;
  final VoidCallback onGoogle;
  final VoidCallback onPaste;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.tonalIcon(
              onPressed: onGoogle,
              icon: const Icon(Icons.travel_explore_rounded, size: 18),
              label: const Text('Google Images'),
            ),
            FilledButton.tonalIcon(
              onPressed: pasting ? null : onPaste,
              icon: const Icon(Icons.content_paste_rounded, size: 18),
              label: const Text('Paste picture'),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          'Copy a picture in your browser, then press Ctrl+V here.',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: context.colors.onSurfaceVariant),
        ),
      ],
    ),
  );
}

/// Grey covers with a label line where the results will appear.
class _CoverSkeleton extends StatelessWidget {
  const _CoverSkeleton();

  @override
  Widget build(BuildContext context) => GridView.builder(
    physics: const NeverScrollableScrollPhysics(),
    padding: const EdgeInsets.symmetric(horizontal: 16),
    gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
      maxCrossAxisExtent: 160,
      mainAxisSpacing: 12,
      crossAxisSpacing: 8,
      childAspectRatio: 0.72,
    ),
    itemCount: 12,
    itemBuilder: (_, _) => const Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AspectRatio(aspectRatio: 1, child: Skeleton(radius: Radii.small)),
        SizedBox(height: 6),
        FractionallySizedBox(widthFactor: 0.7, child: Skeleton(height: 10)),
      ],
    ),
  );
}

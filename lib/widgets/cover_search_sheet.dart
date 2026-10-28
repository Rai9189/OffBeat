import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../screens/google_images_screen.dart';
import '../services/audio_permission.dart';
import '../services/cover_search.dart';

/// Searches covers online and returns the picked image, or null.
Future<Uint8List?> showCoverSearch(BuildContext context, String query) =>
    showModalBottomSheet<Uint8List>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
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

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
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
        SnackBar(content: Text("Couldn't download the cover: $error")),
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
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: TextField(
            controller: _query,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _search(),
            decoration: InputDecoration(
              hintText: 'Artist and title',
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(
                tooltip: 'Search',
                icon: const Icon(Icons.search_rounded),
                onPressed: _search,
              ),
            ),
          ),
        ),
        Expanded(
          child: FutureBuilder(
            future: _results,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError) {
                return _Message(
                  "Couldn't search. Check your internet connection.\n"
                  '${snapshot.error}',
                );
              }
              final covers = snapshot.data!;
              if (covers.isEmpty) {
                return const _Message(
                  'No covers found. Try other words or Google Images.',
                );
              }
              return GridView.builder(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 160,
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                ),
                itemCount: covers.length,
                itemBuilder: (context, index) {
                  final cover = covers[index];
                  return Tooltip(
                    message: cover.label,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(Radii.small),
                      onTap: _downloading == null ? () => _pick(cover) : null,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(Radii.small),
                            child: Image.network(
                              cover.thumbnail,
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) => ColoredBox(
                                color: context.colors.surfaceContainer,
                              ),
                            ),
                          ),
                          if (_downloading == cover.full)
                            const Center(child: CircularProgressIndicator()),
                        ],
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: OutlinedButton.icon(
              onPressed: _openGoogle,
              icon: const Icon(Icons.travel_explore_rounded),
              label: const Text('Not here? Search Google Images'),
            ),
          ),
        ),
      ],
    );
  }
}

class _Message extends StatelessWidget {
  const _Message(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Text(text, textAlign: TextAlign.center),
    ),
  );
}

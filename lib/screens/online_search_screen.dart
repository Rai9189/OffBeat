import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme.dart';
import '../providers/online_provider.dart';
import '../providers/player_provider.dart';
import '../widgets/empty_state.dart';
import '../widgets/glass.dart';
import '../widgets/song_list.dart';
import '../widgets/song_tile.dart';

/// Searches YouTube. A tap plays the results from that song; ⋮ adds one to
/// the queue, a playlist or the favorites (which keeps it in the library).
class OnlineSearchScreen extends ConsumerStatefulWidget {
  const OnlineSearchScreen({super.key, this.query = ''});

  /// What to search for straight away, e.g. from the Library's search.
  final String query;

  static Route<void> route({String query = ''}) =>
      MaterialPageRoute(builder: (_) => OnlineSearchScreen(query: query));

  @override
  ConsumerState<OnlineSearchScreen> createState() => _OnlineSearchScreenState();
}

class _OnlineSearchScreenState extends ConsumerState<OnlineSearchScreen> {
  late final _field = TextEditingController(text: widget.query);
  late String _query = widget.query;
  Timer? _typing;

  @override
  void dispose() {
    _typing?.cancel();
    _field.dispose();
    super.dispose();
  }

  /// Searches once typing pauses, instead of on every letter.
  void _onChanged(String text) {
    _typing?.cancel();
    _typing = Timer(const Duration(milliseconds: 600), () => _search(text));
  }

  void _search(String text) {
    _typing?.cancel();
    if (text.trim() != _query.trim()) setState(() => _query = text);
  }

  @override
  Widget build(BuildContext context) {
    final results = ref.watch(youtubeSearchProvider(_query));
    final current = ref.watch(currentSongProvider).value;
    final isPlaying = ref.watch(playerStateProvider).value?.playing ?? false;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        flexibleSpace: const Glass(),
        titleSpacing: 0,
        title: TextField(
          controller: _field,
          autofocus: widget.query.isEmpty,
          textInputAction: TextInputAction.search,
          decoration: const InputDecoration(
            hintText: 'Search YouTube',
            isDense: true,
            prefixIcon: Icon(Icons.search_rounded),
          ),
          onChanged: _onChanged,
          onSubmitted: _search,
        ),
        actions: const [SizedBox(width: 12)],
      ),
      body: switch (results) {
        _ when _query.trim().isEmpty => const EmptyState(
          icon: Icons.public_outlined,
          title: 'Search YouTube',
          hint: 'Find a song you don\'t have yet and play it right away.',
        ),
        AsyncError() => EmptyState(
          icon: Icons.cloud_off_outlined,
          title: "Can't reach YouTube",
          hint: 'Check your internet connection. Your own songs still play.',
          action: FilledButton.icon(
            onPressed: () => ref.invalidate(youtubeSearchProvider(_query)),
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Try again'),
          ),
        ),
        AsyncData(value: final songs) when songs.isEmpty => const EmptyState(
          icon: Icons.search_off_rounded,
          title: 'Nothing found',
          hint: 'Try other words, or the artist and the title.',
        ),
        AsyncData(value: final songs) => ListView.builder(
          padding: EdgeInsets.only(
            bottom: MediaQuery.paddingOf(context).bottom + 16,
          ),
          itemCount: songs.length,
          itemBuilder: (context, index) {
            final song = songs[index];
            return SongRightClick(
              song: song,
              child: SongTile(
                song: song,
                isCurrent: song == current,
                isPlaying: isPlaying,
                onTap: () => playSongs(context, ref, songs, index),
                trailing: SongMoreButton(song: song),
              ),
            );
          },
        ),
        _ => Center(
          child: CircularProgressIndicator(color: context.colors.primary),
        ),
      },
    );
  }
}

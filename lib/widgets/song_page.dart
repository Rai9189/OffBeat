import 'package:flutter/material.dart';

import '../core/layout.dart';
import '../core/theme.dart';
import '../models/song.dart';
import 'cover_art.dart';
import 'cover_backdrop.dart';

/// A page that works on one song: the lyrics editor, Sync lyrics, Add
/// translation. On the laptop the song's blurred cover fills it, as on Edit
/// song (where these open from) and Now Playing, and the top bar names the
/// song, so the page doesn't read as an empty black window and it's clear
/// which song is open. A phone keeps the plain page.
class SongPage extends StatelessWidget {
  const SongPage({
    super.key,
    required this.title,
    required this.song,
    required this.body,
    this.actions,
  });

  final String title;
  final Song? song;
  final Widget body;
  final List<Widget>? actions;

  @override
  Widget build(BuildContext context) {
    final song = this.song;
    if (!context.isWideLayout || song == null) {
      return Scaffold(
        appBar: AppBar(title: Text(title), actions: actions),
        body: body,
      );
    }
    final colors = context.colors;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: Row(
          children: [
            Text(title),
            const SizedBox(width: 20),
            CoverArt(
              coverPath: song.coverPath,
              title: song.title,
              artist: song.artist,
              size: 32,
            ),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                song.artist.isEmpty
                    ? song.title
                    : '${song.title} · ${song.artist}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodyLarge
                    ?.copyWith(color: colors.onSurfaceVariant),
              ),
            ),
          ],
        ),
        actions: actions,
      ),
      body: Stack(
        children: [
          Positioned.fill(child: CoverBackdrop(coverPath: song.coverPath)),
          // Below the see-through top bar.
          Padding(
            padding: EdgeInsets.only(
              top: MediaQuery.paddingOf(context).top + kToolbarHeight,
            ),
            child: body,
          ),
        ],
      ),
    );
  }
}

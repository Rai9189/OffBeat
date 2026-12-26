part of '../settings_screen.dart';

/// About OffBeat: the app, the library in numbers and its favorites, and
/// when it uses the internet. Cards side by side on a laptop.
class AboutScreen extends ConsumerWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    final muted = context.colors.onSurfaceVariant;
    final songs = ref.watch(songsProvider).value ?? const <Song>[];

    // Small capitals over a card's contents, like a cassette label.
    Widget caption(String text) => Text(
      text.toUpperCase(),
      style: textTheme.labelSmall?.copyWith(color: muted, letterSpacing: 1.4),
    );

    final app = _AboutCard(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // On a tile, like the app's icon.
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: context.colors.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(Radii.large),
              ),
              child: SvgPicture.asset(
                'assets/logo/offbeat.svg',
                width: 56,
                height: 56,
              ),
            ),
            const SizedBox(height: 14),
            Text('OffBeat', style: textTheme.headlineSmall),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
              decoration: BoxDecoration(
                color: context.colors.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                'Version $appVersionLabel',
                style: textTheme.labelMedium?.copyWith(color: muted),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'Your music, on your own devices.',
              textAlign: TextAlign.center,
              style: textTheme.bodyMedium?.copyWith(color: muted),
            ),
          ],
        ),
      ),
    );

    // The library in numbers, on one card.
    final bytes = songs.fold<int>(0, (sum, song) => sum + (song.size ?? 0));
    final plays = songs.fold<int>(0, (sum, song) => sum + song.playCount);
    final length = songs.fold(
      Duration.zero,
      (sum, song) => sum + (song.duration ?? Duration.zero),
    );
    final since = songs
        .map((song) => song.addedAt)
        .whereType<DateTime>()
        .fold<DateTime?>(
          null,
          (first, date) => first == null || date.isBefore(first) ? date : first,
        );
    Widget number(String value, String label) => Expanded(
      child: Column(
        children: [
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: textTheme.headlineSmall?.copyWith(
              color: context.colors.primary,
              fontWeight: FontWeight.w700,
            ),
          ),
          Text(label, style: textTheme.bodySmall?.copyWith(color: muted)),
        ],
      ),
    );
    final library = _AboutCard(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            caption('Your library'),
            const SizedBox(height: 14),
            IntrinsicHeight(
              child: Row(
                children: [
                  number('${songs.length}', 'songs'),
                  const VerticalDivider(width: 1),
                  number(
                    length.inHours > 0
                        ? '${length.inHours} h'
                        : '${length.inMinutes} min',
                    'of music',
                  ),
                  const VerticalDivider(width: 1),
                  number(
                    bytes >= 1 << 30
                        ? '${(bytes / (1 << 30)).toStringAsFixed(1)} GB'
                        : '${bytes >> 20} MB',
                    'on disk',
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            const Divider(height: 1),
            const SizedBox(height: 12),
            Center(
              child: Text(
                [
                  '$plays plays',
                  if (since != null) 'since ${shortDate(since)}',
                ].join('  ·  '),
                style: textTheme.bodyMedium?.copyWith(color: muted),
              ),
            ),
          ],
        ),
      ),
    );

    // The most played song and artist, once something has been played.
    final played = [...songs.where((song) => song.playCount > 0)]
      ..sort((a, b) => b.playCount.compareTo(a.playCount));
    final byArtist = <String, int>{};
    for (final song in played) {
      if (song.artist == Song.unknownArtist) continue;
      byArtist[song.artist] = (byArtist[song.artist] ?? 0) + song.playCount;
    }
    final topArtist = byArtist.entries.fold<MapEntry<String, int>?>(
      null,
      (best, e) => best == null || e.value > best.value ? e : best,
    );
    // A big cover on top on a phone; beside the text on a laptop, where a
    // cover as wide as half the window would be too much.
    Widget Function(bool wide) top(
      String label,
      String? cover,
      String title,
      int count,
    ) => (wide) {
      final text = [
        caption(label),
        const SizedBox(height: 4),
        Text(
          title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: textTheme.titleMedium,
        ),
        Text(
          '$count plays',
          style: textTheme.bodySmall?.copyWith(color: muted),
        ),
      ];
      return _AboutCard(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: wide
              ? Row(
                  children: [
                    CoverArt(coverPath: cover, title: title, size: 96),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: text,
                      ),
                    ),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    CoverArt(coverPath: cover, title: title),
                    const SizedBox(height: 10),
                    ...text,
                  ],
                ),
        ),
      );
    };
    final favorites = [
      if (topArtist != null)
        top(
          'Top artist',
          played
              .where((s) => s.artist == topArtist.key && s.coverPath != null)
              .firstOrNull
              ?.coverPath,
          topArtist.key,
          topArtist.value,
        ),
      if (played.firstOrNull case final song?)
        top('Top song', song.coverPath, song.title, song.playCount),
    ];

    final privacy = _AboutCard(
      child: Column(
        children: [
          const ListTile(
            leading: Icon(Icons.lock_outline_rounded),
            title: Text('No account, no tracking'),
            subtitle: Text('Plays the music files on this device'),
          ),
          ListTile(
            leading: const Icon(Icons.public_outlined),
            title: const Text(
              'Internet only when you ask, and once a day for updates',
            ),
            subtitle: Text(
              Platform.isWindows
                  ? 'Covers from iTunes, lyrics from LRCLIB, songs from '
                        'YouTube, and the karaoke model once'
                  : 'Covers from iTunes, lyrics from LRCLIB',
            ),
          ),
          const ListTile(
            leading: Icon(Icons.wifi_rounded),
            title: Text('Sync and karaoke stay at home'),
            subtitle: Text(
              'Phone and laptop talk over your own Wi-Fi, encrypted',
            ),
          ),
        ],
      ),
    );
    final more = _AboutCard(
      child: Column(
        children: [
          const _UpdateRows(),
          ListTile(
            leading: const Icon(Icons.description_outlined),
            title: const Text('Open-source licenses'),
            subtitle: const Text('The libraries OffBeat is built with'),
            trailing: Icon(Icons.chevron_right_rounded, color: muted),
            onTap: () => showLicensePage(
              context: context,
              applicationName: 'OffBeat',
              applicationVersion: appVersionLabel,
            ),
          ),
          if (Platform.isWindows)
            ListTile(
              leading: const Icon(Icons.folder_open_outlined),
              title: const Text('Open data folder'),
              subtitle: const Text(
                'The library, playlists, covers and karaoke files',
              ),
              trailing: Icon(Icons.open_in_new_rounded, color: muted),
              onTap: () async => Process.start('explorer', [
                (await getApplicationSupportDirectory()).path,
              ]),
            ),
        ],
      ),
    );

    return _SettingsPage(
      title: 'About',
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: LayoutBuilder(
            builder: (context, box) {
              final wide = box.maxWidth >= 640;
              // Side by side on a laptop, one under another on a phone.
              // [even] makes side-by-side cards equally tall.
              Widget row(List<Widget> cards, {bool even = false}) {
                if (!wide) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final (i, card) in cards.indexed) ...[
                        if (i > 0) const SizedBox(height: 12),
                        card,
                      ],
                    ],
                  );
                }
                final line = Row(
                  crossAxisAlignment: even
                      ? CrossAxisAlignment.stretch
                      : CrossAxisAlignment.start,
                  children: [
                    for (final (i, card) in cards.indexed) ...[
                      if (i > 0) const SizedBox(width: 12),
                      Expanded(child: card),
                    ],
                  ],
                );
                return even ? IntrinsicHeight(child: line) : line;
              }

              return Column(
                children: [
                  row([app, library], even: true),
                  if (favorites.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    // Two side by side even on a phone, so the covers
                    // stay a sensible size.
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final (i, card) in favorites.indexed) ...[
                          if (i > 0) const SizedBox(width: 12),
                          Expanded(child: card(wide)),
                        ],
                        if (favorites.length == 1) ...[
                          const SizedBox(width: 12),
                          const Expanded(child: SizedBox()),
                        ],
                      ],
                    ),
                  ],
                  const SizedBox(height: 12),
                  row([privacy, more]),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

/// Looking for a new version now, and how to hear of one.
class _UpdateRows extends ConsumerWidget {
  const _UpdateRows();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final update = ref.watch(updateProvider);
    final notifier = ref.read(updateProvider.notifier);
    final newer = update.newer;
    return Column(
      children: [
        if (newer != null)
          ListTile(
            leading: Icon(
              Icons.system_update_alt_rounded,
              color: context.colors.primary,
            ),
            title: Text('OffBeat ${newer.version} is available'),
            subtitle: const Text("See what's new"),
            trailing: FilledButton(
              onPressed: () => showUpdate(context, ref),
              child: Text(switch (update.step) {
                UpdateStep.none => 'Update',
                UpdateStep.downloading => '${(update.progress * 100).round()}%',
                UpdateStep.ready || UpdateStep.installing => 'Install',
              }),
            ),
            onTap: () => showUpdate(context, ref),
          ),
        ListTile(
          leading: const Icon(Icons.refresh_rounded),
          title: const Text('Check for updates'),
          subtitle: Text(
            update.checking
                ? 'Checking…'
                : update.problem ??
                      switch (update.checkedAt) {
                        null => 'Not checked yet',
                        final at when newer != null => 'Checked ${_day(at)}',
                        final at => "You're up to date · checked ${_day(at)}",
                      },
          ),
          onTap: update.checking ? null : notifier.checkNow,
        ),
        SwitchListTile(
          secondary: const Icon(Icons.notifications_none_rounded),
          title: const Text('Pop-up for new versions'),
          subtitle: const Text('When off, you only get a short message'),
          value: update.popup,
          onChanged: notifier.setPopup,
        ),
      ],
    );
  }

  /// "today", "yesterday" or the date.
  static String _day(DateTime at) {
    final now = DateTime.now();
    if (DateUtils.isSameDay(at, now)) return 'today';
    if (DateUtils.isSameDay(at, DateUtils.addDaysToDate(now, -1))) {
      return 'yesterday';
    }
    return shortDate(at);
  }
}

/// A rounded card like the settings groups, sized by where it's placed.
class _AboutCard extends StatelessWidget {
  const _AboutCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    clipBehavior: Clip.antiAlias,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(Radii.medium),
    ),
    child: child,
  );
}

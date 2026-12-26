part of '../settings_screen.dart';

/// Merges playlists, favorites, plays, hidden songs and romaji fixes with
/// OffBeat on another device on the same Wi-Fi, and copies songs only one
/// side has. The two are paired once, by comparing a number on both
/// screens. The work lives in [syncProvider], so leaving this page doesn't
/// stop it.
class SyncSettingsScreen extends ConsumerStatefulWidget {
  const SyncSettingsScreen({super.key});

  @override
  ConsumerState<SyncSettingsScreen> createState() => _SyncSettingsState();
}

class _SyncSettingsState extends ConsumerState<SyncSettingsScreen> {
  static final _hosts = !Platform.isAndroid;

  /// Songs ticked to copy here, and to send there.
  final _pickedThere = <int>{};
  final _pickedHere = <String>{};

  /// Songs ticked to bring up to date, by the other side's index.
  final _pickedChanged = <int>{};

  /// Which copy to keep where the user chose, by the other side's index:
  /// true for theirs. Others keep the newer one.
  final _keepTheirs = <int, bool>{};

  bool _keepsTheirs(ChangedSong song) =>
      _keepTheirs[song.theirs.index] ?? song.theirsNewer;

  /// Kept for [dispose], where ref can't be used any more.
  late final SyncSession _sync;

  @override
  void initState() {
    super.initState();
    _sync = ref.read(syncProvider.notifier);
    final state = ref.read(syncProvider);
    if (_hosts) {
      // After the build: providers can't change during it.
      Future.microtask(() => _sync.setPageOpen(true));
    } else if (state.syncedAt == null) {
      Future.microtask(_sync.startSearch);
    }
  }

  @override
  void dispose() {
    // Searching keeps Wi-Fi awake, and phones pair only with this page open.
    // After the tree settles: providers can't change while it's torn down.
    Future.microtask(
      _hosts ? () => _sync.setPageOpen(false) : _sync.stopSearch,
    );
    super.dispose();
  }

  /// Pairs with [peer] and syncs right away: that is what it was for.
  Future<void> _pair(SyncPeer peer) async {
    final paired = await _sync.pairWith(
      peer,
      (number, gone) async =>
          mounted &&
          await showPairDialog(
            context,
            device: peer.name,
            number: number,
            gone: gone,
          ),
    );
    if (paired) await _sync.syncWith(peer);
  }

  /// A phone wants to pair with this laptop.
  Future<void> _answer(PairRequest request) async => _sync.answerPairing(
    request,
    await showPairDialog(
      context,
      device: request.name,
      number: request.number,
      gone: request.gone,
    ),
  );

  Future<void> _forget(Paired device) async {
    final sure = await showConfirmDialog(
      context,
      title: 'Forget ${device.name}?',
      message:
          'They stop syncing until you pair them again. Songs, playlists '
          'and karaoke already here stay.',
      confirmLabel: 'Forget',
    );
    if (sure) await _sync.forget(device);
  }

  Widget _forgetButton(Paired device) => IconButton(
    tooltip: 'Forget ${device.name}',
    icon: const Icon(Icons.link_off_rounded),
    onPressed: () => _forget(device),
  );

  static String _count(int n) => '$n ${n == 1 ? 'song' : 'songs'}';

  static String _megabytes(int bytes) =>
      '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';

  static String _time(DateTime at) =>
      '${at.hour.toString().padLeft(2, '0')}:'
      '${at.minute.toString().padLeft(2, '0')}';

  /// The laptop's side: how to pair, its phones, and whether it is there
  /// for them all the time.
  List<Widget> _host(BuildContext context, SyncState state) => [
    SettingsGroup(
      children: [
        ListTile(
          leading: Icon(
            Icons.phonelink_rounded,
            color: state.hosting ? context.colors.primary : null,
          ),
          title: Text(state.hosting ? 'Ready for your phone' : 'Starting…'),
          subtitle: Text(
            state.paired.isEmpty
                ? 'On your phone, open Settings › Sync with laptop and tap '
                      'Pair. You do this only once.'
                : 'Sync from your phone: Settings › Sync with laptop. To add '
                      'another phone, tap Pair there while this page is open.',
          ),
        ),
        SwitchListTile(
          secondary: const Icon(Icons.wifi_tethering_rounded),
          title: const Text('Always ready for your phone'),
          subtitle: const Text(
            'While OffBeat is open, paired phones can sync and get karaoke. '
            'Off: only with this page open.',
          ),
          value: state.ready,
          onChanged: _sync.setReady,
        ),
      ],
    ),
    if (state.paired.isNotEmpty) ...[
      const SettingsSectionHeader('Paired phones'),
      SettingsGroup(
        children: [
          for (final phone in state.paired)
            ListTile(
              leading: const Icon(Icons.smartphone_rounded),
              title: Text(phone.name),
              subtitle: Text('Paired ${shortDate(phone.since)}'),
              trailing: _forgetButton(phone),
            ),
        ],
      ),
    ],
  ];

  /// The phone's list of laptops: the paired ones, there or not, then the
  /// others found.
  Widget _peerList(BuildContext context, SyncState state) {
    final muted = context.colors.onSurfaceVariant;
    final sync = ref.read(syncProvider.notifier);
    final peers = {
      for (final peer in [?state.peer, ...state.peers])
        peer.id ?? peer.address.address: peer,
    };
    final idle = !state.busy && state.progress == null;
    Widget known(Paired laptop) {
      final peer = peers[laptop.id];
      final synced = state.syncedAt != null && state.peer?.id == laptop.id;
      return ListTile(
        leading: const Icon(Icons.laptop_rounded),
        title: Text(laptop.name),
        subtitle: Text(
          synced
              ? '✓ Synced at ${_time(state.syncedAt!)}'
              : peer != null
              ? 'Paired'
              : state.searching
              ? 'Paired · looking for it…'
              : 'Paired · not on this Wi-Fi, or OffBeat is closed there',
          style: synced ? TextStyle(color: context.colors.primary) : null,
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (peer != null)
              synced
                  ? OutlinedButton(
                      onPressed: idle ? () => sync.syncWith(peer) : null,
                      child: const Text('Sync again'),
                    )
                  : FilledButton(
                      onPressed: idle ? () => sync.syncWith(peer) : null,
                      child: const Text('Sync'),
                    ),
            if (idle) _forgetButton(laptop),
          ],
        ),
      );
    }

    final others = [
      for (final peer in peers.values)
        if (sync.pairedWith(peer) == null) peer,
    ];
    return SettingsGroup(
      children: [
        for (final laptop in state.paired) known(laptop),
        for (final peer in others)
          ListTile(
            leading: const Icon(Icons.laptop_rounded),
            title: Text(peer.name),
            subtitle: peer.id == null
                ? const Text('Update OffBeat there to 1.8.1 to sync')
                : null,
            trailing: peer.id == null
                ? null
                : FilledButton(
                    onPressed: idle ? () => _pair(peer) : null,
                    child: const Text('Pair'),
                  ),
          ),
        if (state.searching)
          ListTile(
            leading: const SizedBox.square(
              dimension: 24,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            title: Text(
              peers.isEmpty
                  ? 'Looking for OffBeat on this Wi-Fi…'
                  : 'Still looking…',
              style: TextStyle(color: muted),
            ),
          )
        else
          ListTile(
            leading: Icon(Icons.search_rounded, color: muted),
            title: Text('Search again', style: TextStyle(color: muted)),
            enabled: idle,
            onTap: sync.startSearch,
          ),
      ],
    );
  }

  /// The "only on one side" lists, each with ticks and its button.
  List<Widget> _songsToCopy(BuildContext context, SyncState state) {
    final peer = state.peer;
    if (peer == null ||
        (state.onlyThere.isEmpty &&
            state.onlyHere.isEmpty &&
            state.changed.isEmpty)) {
      return [];
    }
    final sync = ref.read(syncProvider.notifier);
    final idle = state.progress == null && !state.busy;
    final there = [
      for (final s in state.onlyThere)
        if (_pickedThere.contains(s.index)) s,
    ];
    final here = [
      for (final s in state.onlyHere)
        if (_pickedHere.contains(s.path)) s,
    ];
    final changed = [
      for (final s in state.changed)
        if (_pickedChanged.contains(s.theirs.index))
          (song: s, keepTheirs: _keepsTheirs(s)),
    ];
    return [
      if (state.changed.isNotEmpty) ...[
        SettingsSectionHeader(
          'Different on each side · ${state.changed.length}',
        ),
        SettingsGroup(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Text(
                'The same song, but edited or renamed on one side. Tick the '
                'ones to make the same, and pick which copy to keep: the '
                'other is replaced by it, file name too. The newer one is '
                'picked at first.',
                style: TextStyle(color: context.colors.onSurfaceVariant),
              ),
            ),
            for (final song in state.changed)
              _ChangedTile(
                song: song,
                peer: peer.name,
                picked: _pickedChanged.contains(song.theirs.index),
                keepTheirs: _keepsTheirs(song),
                onPicked: idle
                    ? (on) => setState(
                        () => on
                            ? _pickedChanged.add(song.theirs.index)
                            : _pickedChanged.remove(song.theirs.index),
                      )
                    : null,
                onKeep: idle
                    ? (theirs) => setState(() {
                        _keepTheirs[song.theirs.index] = theirs;
                        _pickedChanged.add(song.theirs.index);
                      })
                    : null,
              ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: FilledButton.icon(
                onPressed: idle && changed.isNotEmpty
                    ? () {
                        setState(_pickedChanged.clear);
                        sync.update(changed);
                      }
                    : null,
                icon: const Icon(Icons.sync_rounded),
                label: Text('Update ${_count(changed.length)}'),
              ),
            ),
          ],
        ),
      ],
      if (state.onlyThere.isNotEmpty) ...[
        SettingsSectionHeader(
          'Only on ${peer.name} · ${state.onlyThere.length}',
        ),
        SettingsGroup(
          children: [
            CheckboxListTile(
              title: const Text('All'),
              value: there.length == state.onlyThere.length,
              onChanged: idle
                  ? (all) => setState(() {
                      _pickedThere.clear();
                      if (all ?? false) {
                        _pickedThere.addAll(
                          state.onlyThere.map((s) => s.index),
                        );
                      }
                    })
                  : null,
            ),
            for (final song in state.onlyThere)
              CheckboxListTile(
                dense: true,
                title: Text(
                  song.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  '${song.artist} · ${_megabytes(song.size)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                value: _pickedThere.contains(song.index),
                onChanged: idle
                    ? (on) => setState(
                        () => (on ?? false)
                            ? _pickedThere.add(song.index)
                            : _pickedThere.remove(song.index),
                      )
                    : null,
              ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: FilledButton.icon(
                onPressed: idle && there.isNotEmpty
                    ? () {
                        setState(_pickedThere.clear);
                        sync.copyHere(there);
                      }
                    : null,
                icon: const Icon(Icons.download_rounded),
                label: Text(
                  'Copy ${_count(there.length)} here · '
                  '${_megabytes(there.fold(0, (sum, s) => sum + s.size))}',
                ),
              ),
            ),
          ],
        ),
      ],
      if (state.onlyHere.isNotEmpty) ...[
        SettingsSectionHeader('Only on this device · ${state.onlyHere.length}'),
        SettingsGroup(
          children: [
            ExpansionTile(
              title: Text('Send songs to ${peer.name}'),
              children: [
                CheckboxListTile(
                  title: const Text('All'),
                  value: here.length == state.onlyHere.length,
                  onChanged: idle
                      ? (all) => setState(() {
                          _pickedHere.clear();
                          if (all ?? false) {
                            _pickedHere.addAll(
                              state.onlyHere.map((s) => s.path),
                            );
                          }
                        })
                      : null,
                ),
                for (final song in state.onlyHere)
                  CheckboxListTile(
                    dense: true,
                    title: Text(
                      song.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      song.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    value: _pickedHere.contains(song.path),
                    onChanged: idle
                        ? (on) => setState(
                            () => (on ?? false)
                                ? _pickedHere.add(song.path)
                                : _pickedHere.remove(song.path),
                          )
                        : null,
                  ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: FilledButton.icon(
                    onPressed: idle && here.isNotEmpty
                        ? () {
                            setState(_pickedHere.clear);
                            sync.sendThere(here);
                          }
                        : null,
                    icon: const Icon(Icons.upload_rounded),
                    label: Text('Send ${_count(here.length)} to ${peer.name}'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(syncProvider);
    ref.listen(syncProvider.select((s) => s.pairing), (_, request) {
      if (request != null) _answer(request);
    });
    return _SettingsPage(
      title: 'Sync',
      busy: state.busy,
      children: [
        if (_hosts) ..._host(context, state) else _peerList(context, state),
        if (state.progress case final progress?)
          settingsColumn(
            Padding(
              padding: const EdgeInsets.fromLTRB(32, 16, 32, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(progress),
                  const SizedBox(height: 8),
                  const LinearProgressIndicator(),
                ],
              ),
            ),
          ),
        if (state.message case final message?)
          settingsColumn(
            Padding(
              padding: const EdgeInsets.fromLTRB(32, 16, 32, 0),
              child: SizedBox(width: double.infinity, child: Text(message)),
            ),
          ),
        ..._songsToCopy(context, state),
        _Footnote(
          _hosts
              ? 'Both need the same Wi-Fi, and everything between them is '
                    'encrypted. Sync merges playlists, '
                    'favorites, plays, hidden songs and romaji both ways; it '
                    'never deletes anything. Song files only move when you '
                    'pick them on the phone. Songs from the phone go in '
                    '${ref.watch(inboxProvider)}.'
              : 'To pair, open Settings › Sync with phone on the laptop, on '
                    'the same Wi-Fi. You do this once; everything between '
                    'the two is encrypted.\n\n'
                    'Sync merges playlists, favorites, plays, hidden songs '
                    'and romaji both ways; it never deletes anything.\n\n'
                    'Song files only move when you pick them: copy songs only '
                    'one side has (they go in Music/OffBeat on the phone, and '
                    'in the folder chosen in OffBeat on the laptop), or update '
                    'songs edited on one side. Copies go on while you use the '
                    'rest of OffBeat.',
        ),
      ],
    );
  }
}

/// A song that differs on the two sides: what differs (name, when each
/// copy was last changed), a tick, and which copy to keep.
class _ChangedTile extends StatelessWidget {
  const _ChangedTile({
    required this.song,
    required this.peer,
    required this.picked,
    required this.keepTheirs,
    this.onPicked,
    this.onKeep,
  });

  final ChangedSong song;
  final String peer;
  final bool picked;
  final bool keepTheirs;
  final ValueChanged<bool>? onPicked;
  final ValueChanged<bool>? onKeep;

  @override
  Widget build(BuildContext context) {
    final quiet = TextStyle(color: context.colors.onSurfaceVariant);
    final myName = song.mine.path.split(RegExp(r'[\\/]')).last;
    final renamed = myName.toLowerCase() != song.theirs.file.toLowerCase();
    String side(String who, String name, DateTime changed) =>
        '$who: ${renamed ? '$name · ' : ''}changed ${shortDate(changed)}';
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CheckboxListTile(
            dense: true,
            title: Text(
              song.mine.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              '${side('Here', myName, song.mineModified)}\n'
              '${side(peer, song.theirs.file, song.theirs.modified)}',
              style: quiet,
            ),
            isThreeLine: true,
            value: picked,
            onChanged: onPicked == null ? null : (on) => onPicked!(on ?? false),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Text('Keep', style: quiet),
                const SizedBox(width: 12),
                Flexible(
                  child: SegmentedButton<bool>(
                    showSelectedIcon: false,
                    segments: [
                      const ButtonSegment(value: false, label: Text('Here')),
                      ButtonSegment(
                        value: true,
                        label: Text(
                          peer,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                    selected: {keepTheirs},
                    onSelectionChanged: onKeep == null
                        ? null
                        : (keep) => onKeep!(keep.single),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

part of '../settings_screen.dart';

/// Merges playlists, favorites, plays, hidden songs and romaji fixes with
/// OffBeat on another device on the same Wi-Fi, and copies songs only one
/// side has. The laptop waits with a code; the phone finds it and sends the
/// code. The work lives in [syncProvider], so leaving this page doesn't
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
      if (!state.hosting) _sync.startHost();
    } else if (state.syncedAt == null) {
      _sync.startSearch();
    }
  }

  @override
  void dispose() {
    // Searching keeps Wi-Fi awake; the laptop's waiting has its own limit.
    // After the tree settles: providers can't change while it's torn down.
    if (!_hosts) Future.microtask(_sync.stopSearch);
    super.dispose();
  }

  Future<void> _syncWith(SyncPeer peer) async {
    final sync = ref.read(syncProvider.notifier);
    if (sync.knowsCode(peer)) return sync.syncWith(peer);
    final code = await showNameDialog(
      context,
      title: 'Code on ${peer.name}',
      hint: '• • • •',
      confirmLabel: 'Sync',
      pinLength: 4,
    );
    if (code == null || !mounted) return;
    await sync.syncWith(peer, code);
  }

  static String _count(int n) => '$n ${n == 1 ? 'song' : 'songs'}';

  static String _megabytes(int bytes) =>
      '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';

  static String _time(DateTime at) =>
      '${at.hour.toString().padLeft(2, '0')}:'
      '${at.minute.toString().padLeft(2, '0')}';

  /// The laptop's card: its code while waiting, a button to stop.
  Widget _hostCard(BuildContext context, SyncState state) {
    final muted = context.colors.onSurfaceVariant;
    final sync = ref.read(syncProvider.notifier);
    final code = state.code;
    if (code == null) {
      return SettingsGroup(
        children: [
          ListTile(
            title: const Text('Sync is off'),
            subtitle: const Text('Turn it on to let the phone connect'),
            trailing: FilledButton(
              onPressed: sync.startHost,
              child: const Text('Turn on'),
            ),
          ),
        ],
      );
    }
    return SettingsGroup(
      children: [
        // The code big and alone, readable from the phone's distance.
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
          child: Column(
            children: [
              Text(
                'Ready to sync',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 12),
              Text(
                code.split('').join(' '),
                style: Theme.of(context).textTheme.displayMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: context.colors.primary,
                  letterSpacing: 8,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'On your phone, open Settings › Sync with laptop and type '
                'this code. It stays on while you use OffBeat, and turns off '
                'after ${SyncSession.idleLimit.inMinutes} quiet minutes.',
                textAlign: TextAlign.center,
                style: TextStyle(color: muted),
              ),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: sync.stopHost,
                child: const Text('Turn off'),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// The phone's list of laptops: a synced one says when, and the search
  /// stops once one has synced.
  Widget _peerList(BuildContext context, SyncState state) {
    final muted = context.colors.onSurfaceVariant;
    final sync = ref.read(syncProvider.notifier);
    final peers = {
      for (final peer in [?state.peer, ...state.peers])
        peer.address.address: peer,
    }.values;
    Widget row(SyncPeer peer) {
      final synced =
          state.syncedAt != null && state.peer?.address == peer.address;
      return ListTile(
        leading: const Icon(Icons.laptop_rounded),
        title: Text(peer.name),
        subtitle: synced
            ? Text(
                '✓ Synced at ${_time(state.syncedAt!)}',
                style: TextStyle(color: context.colors.primary),
              )
            : null,
        trailing: synced
            ? OutlinedButton(
                onPressed: state.busy ? null : () => _syncWith(peer),
                child: const Text('Sync again'),
              )
            : FilledButton(
                onPressed: state.busy ? null : () => _syncWith(peer),
                child: const Text('Sync'),
              ),
      );
    }

    return SettingsGroup(
      children: [
        for (final peer in peers) row(peer),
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
    return _SettingsPage(
      title: 'Sync',
      busy: state.busy,
      children: [
        if (_hosts) _hostCard(context, state) else _peerList(context, state),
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
              ? 'Both need the same Wi-Fi. Sync merges playlists, '
                    'favorites, plays, hidden songs and romaji both ways; it '
                    'never deletes anything. Song files only move when you '
                    'pick them on the phone. Songs from the phone go in '
                    '${ref.watch(inboxProvider)}.'
              : 'Open Settings › Sync with phone on the laptop, on the same '
                    'Wi-Fi.\n\n'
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

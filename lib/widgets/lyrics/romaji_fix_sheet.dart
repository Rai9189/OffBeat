part of '../lyrics_view.dart';

/// Picks the word of a line that the song sings differently and says how
/// it's sung, e.g. "ken" (剣) as "tsurugi". Words show as romaji first, so
/// no Japanese is needed: match them to what you hear. Without the
/// dictionary (Windows) the line's kanji are picked instead. The fix holds
/// for the whole song; fixes made before are listed to undo.
class _RomajiFixSheet extends ConsumerStatefulWidget {
  const _RomajiFixSheet({
    required this.songPath,
    required this.line,
    required this.romaji,
  });

  final String songPath;
  final String line;

  /// How the line reads now, when it's been worked out.
  final String? romaji;

  @override
  ConsumerState<_RomajiFixSheet> createState() => _RomajiFixSheetState();
}

class _RomajiFixSheetState extends ConsumerState<_RomajiFixSheet> {
  late final _chars = [
    for (final rune in widget.line.runes) String.fromCharCode(rune),
  ];
  final _picked = <int>{};
  final _reading = TextEditingController();

  /// The whole line's romaji, typed or pasted (e.g. from a lyrics site).
  late final _whole = TextEditingController(text: widget.romaji);

  /// The line's words with their romaji; null without the dictionary.
  late final _words = romajiWords(
    widget.line,
    store: ref.read(readingStoreProvider),
  );
  int? _pickedWord;

  static final _latin = RegExp(r"^[a-zA-Z' -]+$");

  @override
  void dispose() {
    _reading.dispose();
    _whole.dispose();
    super.dispose();
  }

  /// The picked kanji as one word; null when they don't sit side by side.
  String? get _word {
    if (_picked.isEmpty) return null;
    final first = _picked.reduce(min);
    final last = _picked.reduce(max);
    if (last - first + 1 != _picked.length) return null;
    return _chars.sublist(first, last + 1).join();
  }

  Future<void> _save(String word) async {
    final navigator = Navigator.of(context);
    final fixes = ref.read(romajiFixesProvider(widget.songPath).notifier);
    await fixes.set(word, _reading.text.trim().toLowerCase());
    // A line with romaji of its own shows them as written, which would hide
    // this fix: the line goes back to being worked out, with the fix in it.
    await fixes.set(widget.line.trim(), null);
    // Shows the fix: romaji were off.
    if (ref.read(lyricsScriptProvider) == LyricsScript.original) {
      await ref.read(lyricsScriptProvider.notifier).set(LyricsScript.both);
    }
    navigator.pop();
  }

  /// Keeps [_whole] as the line's own romaji; empty goes back to the
  /// worked-out one.
  Future<void> _saveWhole() async {
    final navigator = Navigator.of(context);
    final text = _whole.text.trim();
    // Left as it came (the worked-out romaji): nothing to keep, and keeping
    // it would stop later word fixes from showing in this line.
    final own = ref.read(
      romajiFixesProvider(widget.songPath),
    )[widget.line.trim()];
    if (own == null && text == widget.romaji?.trim()) {
      navigator.pop();
      return;
    }
    await ref
        .read(romajiFixesProvider(widget.songPath).notifier)
        .set(widget.line.trim(), text.isEmpty ? null : text);
    if (ref.read(lyricsScriptProvider) == LyricsScript.original) {
      await ref.read(lyricsScriptProvider.notifier).set(LyricsScript.both);
    }
    navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final fixes = ref.watch(romajiFixesProvider(widget.songPath));
    return FutureBuilder(
      future: _words,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Padding(
            padding: EdgeInsets.all(32),
            child: Center(child: CircularProgressIndicator()),
          );
        }
        final words = snapshot.data;
        return _sheet(context, fixes, words?.isEmpty ?? true ? null : words);
      },
    );
  }

  /// The sheet, picking from [words] or, when null, from the kanji.
  Widget _sheet(
    BuildContext context,
    Map<String, String> fixes,
    List<({String word, String romaji})>? words,
  ) {
    final colors = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final kanji = [
      for (final (i, char) in _chars.indexed)
        if (isKanji(char)) i,
    ];
    final picked = words == null || _pickedWord == null
        ? null
        : words[_pickedWord!];
    final word = words == null ? _word : picked?.word;
    final heard = picked == null ? null : fixes[picked.word] ?? picked.romaji;
    bool ready() => word != null && _latin.hasMatch(_reading.text.trim());
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        16 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Fix romaji', style: textTheme.titleLarge),
          const SizedBox(height: 8),
          Text(widget.line, style: textTheme.titleMedium),
          if (widget.romaji case final romaji?)
            Text(romaji, style: TextStyle(color: colors.onSurfaceVariant)),
          const SizedBox(height: 16),
          if (words != null) ...[
            Text(
              'Tap the word that sounds different in the song',
              style: textTheme.labelLarge,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (i, w) in words.indexed)
                  FilterChip(
                    showCheckmark: false,
                    selected: _pickedWord == i,
                    onSelected: (on) =>
                        setState(() => _pickedWord = on ? i : null),
                    label: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // The romaji first: that's what's compared with
                        // what's heard. A fixed reading shows in the accent.
                        Text(
                          fixes[w.word] ?? w.romaji,
                          style: textTheme.titleMedium?.copyWith(
                            color: fixes.containsKey(w.word)
                                ? colors.primary
                                : null,
                          ),
                        ),
                        Text(
                          w.word,
                          style: textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            ListenableBuilder(
              listenable: _reading,
              builder: (context, _) => TextField(
                controller: _reading,
                autocorrect: false,
                enableSuggestions: false,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) {
                  if (ready()) _save(word!);
                },
                decoration: InputDecoration(
                  labelText: heard == null ? 'Sung as' : '"$heard" is sung as',
                  hintText: 'e.g. tsurugi',
                ),
              ),
            ),
          ] else if (kanji.isEmpty)
            Text(
              'This line has no kanji to fix.',
              style: TextStyle(color: colors.onSurfaceVariant),
            )
          else ...[
            Text(
              'Tap the kanji the song reads differently',
              style: textTheme.labelLarge,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final i in kanji)
                  FilterChip(
                    label: Text(_chars[i], style: textTheme.titleMedium),
                    showCheckmark: false,
                    selected: _picked.contains(i),
                    onSelected: (on) =>
                        setState(() => on ? _picked.add(i) : _picked.remove(i)),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            ListenableBuilder(
              listenable: _reading,
              builder: (context, _) => TextField(
                controller: _reading,
                autocorrect: false,
                enableSuggestions: false,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) {
                  if (ready()) _save(word!);
                },
                decoration: InputDecoration(
                  labelText: word == null ? 'Sung as' : '$word is sung as',
                  hintText: 'e.g. tsurugi',
                  errorText: _picked.isNotEmpty && word == null
                      ? 'Pick kanji that sit next to each other'
                      : null,
                ),
              ),
            ),
          ],
          const SizedBox(height: 20),
          Text('Or type the whole line', style: textTheme.labelLarge),
          const SizedBox(height: 4),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            spacing: 8,
            children: [
              Expanded(
                child: TextField(
                  controller: _whole,
                  autocorrect: false,
                  enableSuggestions: false,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _saveWhole(),
                  decoration: const InputDecoration(
                    hintText: 'e.g. kimi no koe ga',
                    helperText: 'Kept as written. Empty: back to automatic',
                  ),
                ),
              ),
              TextButton(onPressed: _saveWhole, child: const Text('Save line')),
            ],
          ),
          if (fixes.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text('Fixed in this song', style: textTheme.labelLarge),
            for (final MapEntry(key: fixed, value: romaji) in fixes.entries)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text('$fixed → $romaji'),
                trailing: IconButton(
                  tooltip: 'Undo this fix',
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => ref
                      .read(romajiFixesProvider(widget.songPath).notifier)
                      .set(fixed, null),
                ),
              ),
          ],
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.centerRight,
            child: ListenableBuilder(
              listenable: _reading,
              builder: (context, _) {
                return FilledButton(
                  onPressed: ready() ? () => _save(word!) : null,
                  child: const Text('Save word'),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

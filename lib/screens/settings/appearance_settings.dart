part of '../settings_screen.dart';

/// Look: what is behind the pages, and the accent color, chosen from
/// pictures of each rather than names.
class AppearanceSettingsScreen extends ConsumerStatefulWidget {
  const AppearanceSettingsScreen({super.key});

  @override
  ConsumerState<AppearanceSettingsScreen> createState() =>
      _AppearanceSettingsScreenState();
}

class _AppearanceSettingsScreenState
    extends ConsumerState<AppearanceSettingsScreen> {
  /// While a photo is being read or blurred.
  bool _busy = false;

  /// The blur slider while dragging; the photo is redone when it's let go.
  double? _blur;

  Future<void> _pickPhoto() async {
    final files = await FilePicker.pickFiles(
      dialogTitle: 'Choose a background photo',
      type: FileType.image,
    );
    if (files.isEmpty) return;
    final look = ref.read(appearanceProvider);
    await _work(() async {
      final bytes = await files.first.xFile.readAsBytes();
      final path = await setBackdropPhoto(bytes, look.blur);
      await ref
          .read(appearanceProvider.notifier)
          .setBackdrop(Backdrop.photo, photoPath: path);
    });
  }

  Future<void> _reblur(double blur) => _work(() async {
    final path = await blurBackdropPhoto(blur);
    await ref
        .read(appearanceProvider.notifier)
        .setBackdrop(Backdrop.photo, blur: blur, photoPath: path);
  });

  Future<void> _work(Future<void> Function() job) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      await job();
    } catch (error) {
      messenger.showSnackBar(
        toast(
          failureMessage(
            "Couldn't use this photo.",
            error,
            otherwise: 'Pick a JPEG or PNG picture.',
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _blur = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final look = ref.watch(appearanceProvider);
    final appearance = ref.read(appearanceProvider.notifier);
    final cover = ref.watch(
      currentSongProvider.select((s) => s.value?.coverPath),
    );
    final colors = context.colors;

    void choose(Backdrop kind) {
      // The first time, Photo asks for one.
      if (kind == Backdrop.photo && look.photoPath == null) {
        _pickPhoto();
      } else {
        appearance.setBackdrop(kind);
      }
    }

    return _SettingsPage(
      title: 'Look',
      busy: _busy,
      children: [
        const _SubHeader('Background'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: LayoutBuilder(
            builder: (context, box) {
              const gap = 10.0;
              final columns = box.maxWidth > 520 ? 7 : 4;
              final width = (box.maxWidth - gap * (columns - 1)) / columns;
              return Wrap(
                spacing: gap,
                runSpacing: 12,
                children: [
                  for (final kind in Backdrop.values)
                    _BackdropTile(
                      width: width,
                      kind: kind,
                      selected: look.backdrop == kind,
                      look: look,
                      coverPath: cover,
                      onTap: _busy ? null : () => choose(kind),
                    ),
                ],
              );
            },
          ),
        ),
        if (look.backdrop.dims) ...[
          const SizedBox(height: 8),
          _SliderRow(
            label: 'Darken',
            value: look.dim,
            max: 0.9,
            onChanged: (dim) => appearance.setBackdrop(look.backdrop, dim: dim),
          ),
        ],
        if (look.backdrop == Backdrop.photo) ...[
          _SliderRow(
            label: 'Blur',
            value: _blur ?? look.blur,
            max: 16,
            divisions: 8,
            onChanged: _busy ? null : (blur) => setState(() => _blur = blur),
            onChangeEnd: _busy ? null : _reblur,
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _busy ? null : _pickPhoto,
                icon: const Icon(Icons.image_outlined),
                label: const Text('Choose another photo'),
              ),
            ),
          ),
        ],
        if (look.backdrop == Backdrop.plain) ...[
          const _SubHeader('Mode'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SegmentedButton<ThemeMode>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: ThemeMode.dark, label: Text('Dark')),
                ButtonSegment(value: ThemeMode.light, label: Text('Light')),
                ButtonSegment(value: ThemeMode.system, label: Text('Auto')),
              ],
              selected: {look.mode},
              onSelectionChanged: (selection) =>
                  appearance.setMode(selection.single),
            ),
          ),
        ],
        // The laptop has no round mini player cover to spin.
        if (!context.isWideLayout)
          SwitchListTile(
            title: const Text('Spin the cover while playing'),
            subtitle: const Text('The round cover in the mini player turns'),
            value: look.spinCover,
            onChanged: appearance.setSpinCover,
          ),
        const _SubHeader('Accent'),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(
            children: [
              // The cover's own color, as one more choice.
              _AccentDot(
                color: colors.surfaceContainerHigh,
                label: 'Accent from the cover',
                selected: look.accentFromCover,
                onTap: () => appearance.setAccentFromCover(true),
                icon: Icons.album_outlined,
              ),
              for (final (i, color) in OffBeatColors.accents.indexed)
                _AccentDot(
                  // As it will look: the default is ink in light mode.
                  color: AppTheme.accentFor(color, colors.brightness),
                  label: 'Accent color ${i + 1}',
                  selected:
                      !look.accentFromCover &&
                      look.accent.toARGB32() == color.toARGB32(),
                  onTap: () => appearance.setAccent(color),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          child: Text(
            look.accentFromCover
                ? 'The accent follows the cover of the playing song.'
                : 'Buttons, the playing song and switches use this color.',
            style: TextStyle(color: colors.onSurfaceVariant),
          ),
        ),
      ],
    );
  }
}

/// A background as a small picture of itself, with its name under it.
class _BackdropTile extends StatefulWidget {
  const _BackdropTile({
    required this.width,
    required this.kind,
    required this.selected,
    required this.look,
    required this.coverPath,
    required this.onTap,
  });

  final double width;
  final Backdrop kind;
  final bool selected;
  final Appearance look;
  final String? coverPath;
  final VoidCallback? onTap;

  @override
  State<_BackdropTile> createState() => _BackdropTileState();
}

class _BackdropTileState extends State<_BackdropTile> {
  /// Reached with the Tab key: its frame says so.
  var _focused = false;

  @override
  Widget build(BuildContext context) {
    final _BackdropTile(:width, :kind, :selected, :look, :coverPath, :onTap) =
        widget;
    final colors = context.colors;
    final empty =
        (kind == Backdrop.photo && look.photoPath == null) ||
        (kind == Backdrop.cover && coverPath == null);
    return Semantics(
      button: true,
      selected: selected,
      label: '${kind.label} background',
      child: InkWell(
        borderRadius: BorderRadius.circular(Radii.medium + 2),
        onTap: onTap,
        onFocusChange: (focused) => setState(() => _focused = focused),
        child: SizedBox(
          width: width,
          child: Column(
            children: [
              AnimatedContainer(
                duration: context.motion(const Duration(milliseconds: 150)),
                height: width * 1.4,
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(Radii.medium + 2),
                  // A frame on every tile: the patterned ones (Vinyl, Speaker,
                  // Tape) blended into the page and looked switched off.
                  border: Border.all(
                    color: _focused
                        ? colors.onSurface
                        : selected
                        ? colors.primary
                        : colors.outlineVariant,
                    width: _focused ? 4 : 2,
                  ),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(Radii.medium - 1),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      BackdropView(
                        kind: kind,
                        dim: kind.dims ? look.dim : 0,
                        photoPath: look.photoPath,
                        coverPath: coverPath,
                      ),
                      if (kind == Backdrop.plain)
                        // Half dark, half light: it follows the mode.
                        Align(
                          alignment: Alignment.bottomCenter,
                          child: FractionallySizedBox(
                            heightFactor: 0.4,
                            widthFactor: 1,
                            child: ColoredBox(color: OffBeatColors.paper),
                          ),
                        ),
                      if (empty)
                        Icon(
                          kind == Backdrop.photo
                              ? Icons.add_photo_alternate_outlined
                              : Icons.album_outlined,
                          color: colors.onSurfaceVariant,
                        ),
                      if (selected)
                        Align(
                          alignment: Alignment.topRight,
                          child: Padding(
                            padding: const EdgeInsets.all(4),
                            child: Icon(
                              Icons.check_circle_rounded,
                              size: 18,
                              color: colors.primary,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                kind.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: selected ? colors.primary : colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A named slider in one row.
class _SliderRow extends StatelessWidget {
  const _SliderRow({
    required this.label,
    required this.value,
    required this.max,
    required this.onChanged,
    this.divisions,
    this.onChangeEnd,
  });

  final String label;
  final double value;
  final double max;
  final int? divisions;
  final ValueChanged<double>? onChanged;
  final ValueChanged<double>? onChangeEnd;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 16, right: 4),
    child: Row(
      children: [
        SizedBox(width: 64, child: Text(label)),
        Expanded(
          child: Slider(
            value: value.clamp(0, max),
            max: max,
            divisions: divisions,
            onChanged: onChanged,
            onChangeEnd: onChangeEnd,
          ),
        ),
      ],
    ),
  );
}

/// A round color swatch; the chosen one shows a check mark.
class _AccentDot extends StatelessWidget {
  const _AccentDot({
    required this.color,
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
  });

  final Color color;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  /// Shown on the swatch when it isn't a plain color (e.g. from the cover).
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: label,
      child: Semantics(
        label: label,
        selected: selected,
        button: true,
        child: InkResponse(
          onTap: onTap,
          radius: 24,
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected
                      ? context.colors.onSurface
                      : Colors.transparent,
                  width: 2,
                ),
              ),
              child: selected
                  ? Icon(
                      Icons.check_rounded,
                      size: 20,
                      color: icon != null
                          ? context.colors.primary
                          : ThemeData.estimateBrightnessForColor(color) ==
                                Brightness.dark
                          ? Colors.white
                          : OffBeatColors.ink,
                    )
                  : icon == null
                  ? null
                  : Icon(icon, size: 20, color: context.colors.onSurface),
            ),
          ),
        ),
      ),
    );
  }
}

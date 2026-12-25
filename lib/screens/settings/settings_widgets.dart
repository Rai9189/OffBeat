part of '../settings_screen.dart';

/// A settings page: glass top bar, then its cards.
class _SettingsPage extends StatelessWidget {
  const _SettingsPage({
    required this.title,
    required this.children,
    this.busy = false,
  });

  final String title;
  final List<Widget> children;
  final bool busy;

  @override
  Widget build(BuildContext context) => Scaffold(
    extendBodyBehindAppBar: true,
    appBar: settingsAppBar(title, busy: busy),
    body: ListView(
      children: [
        const SizedBox(height: 8),
        // Every row within the settings column, not only the cards, so a
        // switch or a picker doesn't run across the whole laptop window.
        for (final child in children) settingsColumn(child),
        const SizedBox(height: 24),
      ],
    ),
  );
}

/// A row of the main Settings page: icon key, name, current value, ›.
class _CategoryRow extends StatelessWidget {
  const _CategoryRow({
    required this.icon,
    required this.title,
    required this.onTap,
    this.value,
    this.selected = false,
  });

  final IconData icon;
  final String title;
  final String? value;
  final VoidCallback onTap;

  /// The page showing beside the list, on a laptop.
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final muted = context.colors.onSurfaceVariant;
    return ListTile(
      selected: selected,
      selectedTileColor: context.colors.primary.withValues(alpha: 0.12),
      leading: _IconKey(icon),
      title: Text(title),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (value case final value?)
            Text(value, style: TextStyle(color: muted)),
          Icon(Icons.chevron_right_rounded, color: muted),
        ],
      ),
      onTap: onTap,
    );
  }
}

/// Rows that belong together, on one rounded card.
/// Settings read as one column, at most this wide on a laptop (lined up
/// under the page title). Wide enough to fill the settings pane on a laptop;
/// on a big monitor the column sits in the middle of the pane, so the room
/// left over is shared out on both sides instead of piling up on the right.
const settingsMaxWidth = 960.0;

/// [child] kept within [settingsMaxWidth] (plus its side margins), centred.
Widget settingsColumn(Widget child) => Align(
  child: ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: settingsMaxWidth + 32),
    child: child,
  ),
);

class SettingsGroup extends StatelessWidget {
  const SettingsGroup({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return settingsColumn(
      Card(
        margin: const EdgeInsets.symmetric(horizontal: 16),
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.medium),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: children,
        ),
      ),
    );
  }
}

class SettingsSectionHeader extends StatelessWidget {
  const SettingsSectionHeader(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) {
    return settingsColumn(
      Padding(
        padding: const EdgeInsets.fromLTRB(32, 24, 16, 8),
        child: SizedBox(
          width: double.infinity,
          child: Text(
            title,
            style: Theme.of(context).textTheme.labelLarge
                ?.copyWith(color: context.colors.primary),
          ),
        ),
      ),
    );
  }
}

/// "2 ›" at the end of a row that opens another page.
class _CountChevron extends StatelessWidget {
  const _CountChevron(this.count);

  final int count;

  @override
  Widget build(BuildContext context) {
    final color = context.colors.onSurfaceVariant;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (count > 0) Text('$count', style: TextStyle(color: color)),
        Icon(Icons.chevron_right_rounded, color: color),
      ],
    );
  }
}

class _SubHeader extends StatelessWidget {
  const _SubHeader(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      // The same accent label as SettingsSectionHeader.
      child: Text(
        title,
        style: Theme.of(context).textTheme.labelLarge
            ?.copyWith(color: context.colors.primary),
      ),
    );
  }
}

/// A dark key with an ivory symbol, like the buttons on an amplifier: every
/// settings row the same, so the accent stays for what's playing.
class _IconKey extends StatelessWidget {
  const _IconKey(this.icon);

  final IconData icon;

  @override
  Widget build(BuildContext context) => Container(
    width: 32,
    height: 32,
    decoration: BoxDecoration(
      color: context.colors.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(Radii.small),
      border: Border.all(
        color: context.colors.onSurface.withValues(alpha: 0.06),
      ),
    ),
    child: Icon(icon, size: 18, color: context.colors.onSurface),
  );
}

/// A quiet note under a card.
class _Footnote extends StatelessWidget {
  const _Footnote(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => settingsColumn(
    Padding(
      padding: const EdgeInsets.fromLTRB(32, 8, 32, 0),
      child: SizedBox(
        width: double.infinity,
        child: Text(
          text,
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: context.colors.onSurfaceVariant),
        ),
      ),
    ),
  );
}

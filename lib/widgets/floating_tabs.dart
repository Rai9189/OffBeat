import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/theme.dart';
import 'glass.dart';

/// One tab of [FloatingTabs].
typedef TabItem = ({IconData icon, IconData selectedIcon, String label});

/// The phone's tab bar: a glass pill of tabs, the chosen one on a rounded
/// highlight that slides to the next tab, like the tab bars on iPhone.
/// Icons 26 dp over 10 sp labels, 4 dp in from the pill's edge.
class FloatingTabs extends StatelessWidget {
  const FloatingTabs({
    super.key,
    required this.tabs,
    required this.selected,
    this.position,
    required this.onSelect,
  });

  final List<TabItem> tabs;
  final int selected;

  /// Where the highlight is while a swipe moves it (1.5 = between the
  /// second and third tab); null to rest on [selected].
  final double? position;
  final ValueChanged<int> onSelect;

  /// Height of the pill, so the round buttons beside it can match.
  static const height = 62.0;

  static const _inset = 4.0;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final duration = context.motion(const Duration(milliseconds: 280));
    return Glass(
      color: colors.glassRaised,
      borderRadius: BorderRadius.circular(Radii.pill),
      outlined: true,
      child: SizedBox(
        height: height,
        child: Padding(
          padding: const EdgeInsets.all(_inset),
          child: LayoutBuilder(
            builder: (context, box) {
              final width = box.maxWidth / tabs.length;
              return Stack(
                children: [
                  // The highlight under the chosen tab.
                  AnimatedPositioned(
                    duration: position == null ? duration : Duration.zero,
                    curve: Curves.easeOutCubic,
                    left: width * (position ?? selected),
                    top: 0,
                    bottom: 0,
                    width: width,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: colors.onSurface.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(Radii.pill),
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      for (final (index, tab) in tabs.indexed)
                        Expanded(
                          child: _Tab(
                            tab: tab,
                            selected: index == selected,
                            onTap: () {
                              if (index != selected) {
                                HapticFeedback.selectionClick();
                              }
                              onSelect(index);
                            },
                          ),
                        ),
                    ],
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _Tab extends StatelessWidget {
  const _Tab({required this.tab, required this.selected, required this.onTap});

  final TabItem tab;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected
        ? context.colors.primary
        : context.colors.onSurfaceVariant;
    return Semantics(
      selected: selected,
      button: true,
      label: tab.label,
      excludeSemantics: true,
      // The InkWell's own tap is left out along with its label.
      onTap: onTap,
      child: InkWell(
        borderRadius: BorderRadius.circular(Radii.pill),
        onTap: onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              selected ? tab.selectedIcon : tab.icon,
              size: 26,
              color: color,
            ),
            const SizedBox(height: 1),
            // The label is part of the bar's look: it keeps its size when
            // the phone's text is set larger, as tab bars do.
            Text(
              tab.label,
              maxLines: 1,
              overflow: TextOverflow.fade,
              softWrap: false,
              textScaler: TextScaler.noScaling,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.3,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

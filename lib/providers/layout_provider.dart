import 'package:flutter_riverpod/flutter_riverpod.dart';

/// What the laptop layout shows on its right: lyrics, the queue or nothing.
enum SidePanel { lyrics, queue }

final sidePanelProvider = NotifierProvider<SidePanelState, SidePanel?>(
  SidePanelState.new,
);

class SidePanelState extends Notifier<SidePanel?> {
  @override
  SidePanel? build() => null;

  /// Opens [panel], or closes it when it is the one showing.
  void toggle(SidePanel panel) => state = state == panel ? null : panel;

  void close() => state = null;
}

/// On a big window, whether Now Playing shows the lyrics in a column beside
/// the cover and controls.
final lyricsBesideProvider = NotifierProvider<LyricsBeside, bool>(
  LyricsBeside.new,
);

class LyricsBeside extends Notifier<bool> {
  @override
  bool build() => true;

  void toggle() => state = !state;
}

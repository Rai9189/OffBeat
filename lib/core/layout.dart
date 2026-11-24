import 'package:flutter/widgets.dart';

/// Windows wider than this get the laptop layout: sidebar and a player bar
/// along the bottom. A phone turned sideways gets it too.
const wideLayoutWidth = 800.0;

extension Layout on BuildContext {
  /// Whether the laptop layout is showing (measured on the whole window).
  bool get isWideLayout => MediaQuery.sizeOf(this).width > wideLayoutWidth;
}

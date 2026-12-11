import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/core/theme.dart';
import 'package:offbeat/services/home_widget.dart';

void main() {
  test('the widget play circle keeps the dark-mode accent, icon readable', () {
    final green = widgetAccent(OffBeatColors.accent);
    expect(green.color, OffBeatColors.accent);
    expect(green.onColor, OffBeatColors.ink);

    for (final accent in [...OffBeatColors.accents, const Color(0xFF050505)]) {
      final a = widgetAccent(accent);
      expect(
        AppTheme.contrast(a.color, OffBeatColors.surface),
        greaterThanOrEqualTo(4.5),
      );
      expect(AppTheme.contrast(a.onColor, a.color), greaterThanOrEqualTo(3));
    }
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/core/theme.dart';
import 'package:offbeat/widgets/cover_backdrop.dart';

void main() {
  const surface = Color(0xFF141817);
  const text = Colors.white;

  double shade(List<Color>? corners) => backdropShade(
    corners: corners,
    surface: surface,
    text: text,
    atLeast: 0.35,
  );

  test('a dark cover keeps the usual shade', () {
    expect(shade(const [Colors.black, Color(0xFF202020)]), 0.35);
    expect(shade(null), 0.35);
  });

  test('a bright cover gets enough shade for text to read', () {
    const white = Color(0xFFF0F0F0);
    final s = shade(const [Color(0xFF808080), white]);
    expect(s, greaterThan(0.35));
    final behind = Color.lerp(white, surface, s)!;
    expect(AppTheme.contrast(text, behind), greaterThanOrEqualTo(4.5));
  });
}

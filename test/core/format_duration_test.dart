import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/core/utils/format_duration.dart';

void main() {
  test('formats seconds under a minute', () {
    expect(formatDuration(const Duration(seconds: 5)), '0:05');
  });

  test('formats minutes and seconds', () {
    expect(formatDuration(const Duration(minutes: 3, seconds: 27)), '3:27');
  });

  test('formats hours with zero-padded minutes', () {
    expect(
      formatDuration(const Duration(hours: 1, minutes: 2, seconds: 9)),
      '1:02:09',
    );
  });

  test('drops milliseconds', () {
    expect(formatDuration(const Duration(milliseconds: 59999)), '0:59');
  });

  test('treats negative durations as zero', () {
    expect(formatDuration(const Duration(seconds: -3)), '0:00');
  });
}

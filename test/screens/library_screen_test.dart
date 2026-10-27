import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/screens/library_screen.dart';

void main() {
  test('song count label', () {
    expect(songCountLabel(1, 1), '1 song');
    expect(songCountLabel(12, 12), '12 songs');
    expect(songCountLabel(3, 12), '3 of 12 songs');
    expect(songCountLabel(0, 12), '0 of 12 songs');
  });
}

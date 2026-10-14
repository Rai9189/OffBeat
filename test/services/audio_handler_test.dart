import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/services/audio_handler.dart';

void main() {
  group('restartsOnPrevious', () {
    test('goes to the previous song in the first 3 seconds', () {
      expect(restartsOnPrevious(Duration.zero), isFalse);
      expect(restartsOnPrevious(const Duration(seconds: 2)), isFalse);
      expect(restartsOnPrevious(const Duration(seconds: 3)), isFalse);
    });

    test('restarts the current song after 3 seconds', () {
      expect(restartsOnPrevious(const Duration(milliseconds: 3001)), isTrue);
      expect(restartsOnPrevious(const Duration(minutes: 2)), isTrue);
    });
  });
}

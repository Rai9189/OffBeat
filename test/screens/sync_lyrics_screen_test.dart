import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/screens/sync_lyrics_screen.dart';

void main() {
  test('romaji shows only where it reads differently', () {
    expect(romajiToShow('真赤な誓い', 'makka na chikai'), 'makka na chikai');
    expect(romajiToShow('Rewrite the story', 'Rewrite the story'), isNull);
    expect(romajiToShow('真赤な誓い', '  '), isNull);
    expect(romajiToShow('真赤な誓い', null), isNull);
  });
}

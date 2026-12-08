import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/services/tag_writer.dart';

void main() {
  test('lists MP3, FLAC, M4A, OGG, Opus and WAV, any case', () {
    for (final name in [
      'a.mp3',
      'b.FLAC',
      'c.m4a',
      'd.ogg',
      'e.opus',
      'f.Wav',
    ]) {
      expect(isAudioFile('/music/$name'), isTrue, reason: name);
    }
    for (final name in ['cover.jpg', 'song.lrc', 'video.mp4', 'noext']) {
      expect(isAudioFile('/music/$name'), isFalse, reason: name);
    }
  });

  test('tags can be written to MP3, FLAC, M4A and WAV only', () {
    expect(canWriteTags('/m/a.mp3'), isTrue);
    expect(canWriteTags('/m/a.flac'), isTrue);
    expect(canWriteTags('/m/a.M4A'), isTrue);
    expect(canWriteTags('/m/a.ogg'), isFalse);
    expect(canWriteTags('/m/a.wav'), isTrue);
    expect(canWriteTags('/m/a.opus'), isFalse);
  });
}

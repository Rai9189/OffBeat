import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/models/repeat_mode.dart';

void main() {
  test('repeat button cycles off → all → one → off', () {
    expect(PlayerRepeatMode.off.next, PlayerRepeatMode.all);
    expect(PlayerRepeatMode.all.next, PlayerRepeatMode.one);
    expect(PlayerRepeatMode.one.next, PlayerRepeatMode.off);
  });
}

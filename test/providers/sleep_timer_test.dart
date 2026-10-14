import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/providers/sleep_timer_provider.dart';

void main() {
  late ProviderContainer container;
  late int pauses;

  setUp(() {
    pauses = 0;
    container = ProviderContainer(
      overrides: [sleepActionProvider.overrideWithValue(() => pauses++)],
    );
  });

  tearDown(() => container.dispose());

  test('pauses once when the time is up', () {
    fakeAsync((async) {
      container
          .read(sleepTimerProvider.notifier)
          .start(const Duration(minutes: 30));
      expect(container.read(sleepTimerProvider), isNotNull);

      async.elapse(const Duration(minutes: 29));
      expect(pauses, 0);

      async.elapse(const Duration(minutes: 2));
      expect(pauses, 1);
      expect(container.read(sleepTimerProvider), isNull);
    });
  });

  test('cancel stops the timer', () {
    fakeAsync((async) {
      final timer = container.read(sleepTimerProvider.notifier)
        ..start(const Duration(minutes: 15));
      timer.cancel();

      async.elapse(const Duration(hours: 1));
      expect(pauses, 0);
      expect(container.read(sleepTimerProvider), isNull);
    });
  });

  test('starting again replaces the old timer', () {
    fakeAsync((async) {
      container.read(sleepTimerProvider.notifier)
        ..start(const Duration(minutes: 15))
        ..start(const Duration(minutes: 60));

      async.elapse(const Duration(minutes: 30));
      expect(pauses, 0);
      async.elapse(const Duration(minutes: 31));
      expect(pauses, 1);
    });
  });
}

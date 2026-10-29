import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/widgets/seek_bar.dart';

void main() {
  Future<void> pumpSeekBar(
    WidgetTester tester, {
    required Duration position,
    required Duration duration,
    ValueChanged<Duration>? onSeek,
  }) {
    return tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SeekBar(
            position: position,
            duration: duration,
            onSeek: onSeek ?? (_) {},
          ),
        ),
      ),
    );
  }

  testWidgets('shows elapsed and remaining time; a tap shows the length', (
    tester,
  ) async {
    await pumpSeekBar(
      tester,
      position: const Duration(seconds: 65),
      duration: const Duration(minutes: 3, seconds: 20),
    );

    expect(find.text('1:05'), findsOneWidget);
    expect(find.text('-2:15'), findsOneWidget);

    await tester.tap(find.text('-2:15'));
    await tester.pump();
    expect(find.text('3:20'), findsOneWidget);
  });

  testWidgets('is disabled while the duration is unknown', (tester) async {
    await pumpSeekBar(tester, position: Duration.zero, duration: Duration.zero);

    final slider = tester.widget<Slider>(find.byType(Slider));
    expect(slider.onChanged, isNull);
  });

  testWidgets('reports the new position after dragging', (tester) async {
    Duration? seekedTo;
    await pumpSeekBar(
      tester,
      position: Duration.zero,
      duration: const Duration(seconds: 100),
      onSeek: (d) => seekedTo = d,
    );

    await tester.drag(find.byType(Slider), const Offset(200, 0));
    await tester.pumpAndSettle();

    expect(seekedTo, isNotNull);
    expect(seekedTo!, greaterThan(Duration.zero));
  });
}

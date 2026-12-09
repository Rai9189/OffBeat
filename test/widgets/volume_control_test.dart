import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/providers/player_provider.dart';
import 'package:offbeat/widgets/volume_control.dart';

void main() {
  testWidgets('the speaker shows its slider while the mouse is over it', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [volumeProvider.overrideWith((ref) => Stream.value(0.5))],
        child: const MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: VolumeControl(popup: true),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(Slider), findsNothing);

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(find.byType(IconButton)));
    await tester.pump();
    expect(find.byType(Slider), findsOneWidget);
    expect(find.text('50%'), findsOneWidget);

    // Away from both: it closes after a moment's grace.
    await mouse.moveTo(Offset.zero);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(Slider), findsNothing);
  });

  testWidgets('hovering the volume bar shows the percentage', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [volumeProvider.overrideWith((ref) => Stream.value(0.4))],
        child: const MaterialApp(
          home: Scaffold(body: Center(child: VolumeControl())),
        ),
      ),
    );
    await tester.pump();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(find.byType(Slider)));
    await tester.pumpAndSettle();
    expect(find.text('40%'), findsOneWidget);
  });
}

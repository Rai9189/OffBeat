import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/widgets/toast.dart';

void main() {
  Future<void> show(WidgetTester tester, SnackBar bar) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => ScaffoldMessenger.of(context).showSnackBar(bar),
              child: const Text('go'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
  }

  testWidgets('swiped sideways, it goes', (tester) async {
    await show(tester, toast('Saved'));
    expect(find.text('Saved'), findsOneWidget);
    await tester.drag(find.text('Saved'), const Offset(500, 0));
    await tester.pumpAndSettle();
    expect(find.text('Saved'), findsNothing);
  });

  testWidgets('Undo runs, then it leaves', (tester) async {
    var undone = false;
    await show(
      tester,
      toast('Removed', actionLabel: 'Undo', onAction: () => undone = true),
    );
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(undone, isTrue);
    expect(find.text('Removed'), findsNothing);
  });

  testWidgets('leaves by itself when its time is up', (tester) async {
    await show(tester, toast('Saved', duration: const Duration(seconds: 1)));
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('Saved'), findsNothing);
  });

  Future<ScaffoldMessengerState> messenger(WidgetTester tester) async {
    final key = GlobalKey<ScaffoldMessengerState>();
    await tester.pumpWidget(
      MaterialApp(scaffoldMessengerKey: key, home: const Scaffold()),
    );
    return key.currentState!;
  }

  testWidgets('a background message waits behind an Undo', (tester) async {
    final m = await messenger(tester);
    showToast(m, 'Hid 3 songs', actionLabel: 'Undo', onAction: () {});
    await tester.pumpAndSettle();
    showToast(m, "Skipped \"x\": can't play this file");
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Undo'), findsOneWidget);
    expect(find.textContaining('Skipped'), findsNothing);
    // Once the Undo is gone, the waiting message shows.
    for (var i = 0; i < 50; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.textContaining('Skipped'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });

  testWidgets('a plain message is replaced right away', (tester) async {
    final m = await messenger(tester);
    showToast(m, 'First');
    await tester.pumpAndSettle();
    showToast(m, 'Second');
    await tester.pumpAndSettle();
    expect(find.text('First'), findsNothing);
    expect(find.text('Second'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });
}

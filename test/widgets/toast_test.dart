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
}

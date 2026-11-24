import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/widgets/dialogs.dart';

void main() {
  testWidgets('name dialog returns the trimmed name and closes cleanly', (
    tester,
  ) async {
    String? result;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async =>
                  result = await showNameDialog(context, title: 'New playlist'),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '  Road trip ');
    await tester.tap(find.text('Save'));
    // Rebuild the closing dialog, like the keyboard hiding does on Android.
    await tester.pump();
    tester.view.viewInsets = FakeViewPadding.zero;
    addTearDown(tester.view.reset);
    await tester.pumpAndSettle();

    expect(result, 'Road trip');
    expect(find.byType(GlassAlert), findsNothing);
  });
}

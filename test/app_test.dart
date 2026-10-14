import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/app.dart';

void main() {
  testWidgets('app starts on the empty library screen', (tester) async {
    await tester.pumpWidget(const ProviderScope(child: OffBeatApp()));
    await tester.pumpAndSettle();

    expect(find.text('OffBeat'), findsOneWidget);
    expect(find.text('No music yet'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Scan my music'), findsOneWidget);
    expect(
      find.widgetWithText(OutlinedButton, 'Choose music folder'),
      findsOneWidget,
    );
  });
}

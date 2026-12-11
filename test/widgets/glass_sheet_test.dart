import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/widgets/glass.dart';

void main() {
  Future<void> open(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => showGlassSheet<void>(
                context: context,
                builder: (_) => const Text('Inside'),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Inside'), findsOneWidget);
  }

  testWidgets('a phone on its side gets a panel on the right', (tester) async {
    await open(tester, const Size(915, 412));
    expect(find.byType(GlassSidePanel), findsOneWidget);
    expect(find.byType(GlassDialogBox), findsNothing);
    // Half the screen, the page still showing on the left.
    final panel = find.descendant(
      of: find.byType(GlassSidePanel),
      matching: find.byType(Glass),
    );
    expect(tester.getTopLeft(panel).dx, greaterThan(400));
    expect(tester.getSize(panel).height, 412);
  });

  testWidgets('a laptop window gets a dialog in the middle', (tester) async {
    await open(tester, const Size(1280, 800));
    expect(find.byType(GlassDialogBox), findsOneWidget);
    expect(find.byType(GlassSidePanel), findsNothing);
  });

  testWidgets('a phone upright gets a sheet from the bottom', (tester) async {
    await open(tester, const Size(412, 915));
    expect(find.byType(GlassSheet), findsOneWidget);
  });
}

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/widgets/shelf.dart';

Widget shelf() => MaterialApp(
  home: Scaffold(
    body: Shelf(
      title: 'Recently added',
      cardSize: 80,
      lines: 1,
      itemCount: 20,
      itemBuilder: (_, i) => SizedBox(width: 100, child: Text('Card $i')),
    ),
  ),
);

double offset(WidgetTester tester) =>
    tester.state<ScrollableState>(find.byType(Scrollable)).position.pixels;

void main() {
  testWidgets('on a computer, › moves the row and a mouse can drag it', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await tester.pumpWidget(shelf());
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Scroll right'));
    await tester.pumpAndSettle();
    final afterButton = offset(tester);
    expect(afterButton, greaterThan(0));

    await tester.dragFrom(
      tester.getCenter(find.text('Card 8')),
      const Offset(-200, 0),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    expect(offset(tester), greaterThan(afterButton));
    debugDefaultTargetPlatformOverride = null;
  });
}

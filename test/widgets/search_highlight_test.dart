import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/widgets/search_highlight.dart';

void main() {
  testWidgets('the part that matches the search is bold', (tester) async {
    late TextSpan span;
    await tester.pumpWidget(
      MaterialApp(
        home: SearchHighlight(
          query: 'tul',
          child: Builder(
            builder: (context) {
              span = highlightedSpan(context, 'Tulus');
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    final parts = span.children!.cast<TextSpan>();
    expect(parts.map((p) => p.text), ['Tul', 'us']);
    expect(parts.first.style?.fontWeight, FontWeight.w800);
    expect(parts.last.style, isNull);
  });

  testWidgets('without a search the text is left plain', (tester) async {
    late TextSpan span;
    await tester.pumpWidget(
      Builder(
        builder: (context) {
          span = highlightedSpan(context, 'Tulus');
          return const SizedBox();
        },
      ),
    );
    expect(span.text, 'Tulus');
    expect(span.children, isNull);
  });
}

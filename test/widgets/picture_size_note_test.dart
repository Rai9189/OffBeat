import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:offbeat/widgets/picture_size_note.dart';

Uint8List _png(int width, int height) =>
    img.encodePng(img.Image(width: width, height: height));

Future<void> _show(WidgetTester tester, Uint8List bytes) async {
  await tester.runAsync(() async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PictureSizeNote(
            image: MemoryImage(bytes),
            hint: 'Get a bigger one',
          ),
        ),
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 200));
  });
  await tester.pump();
}

void main() {
  test('a picture is small below 500 px on its shorter side', () {
    expect(isSmallPicture(225, 225), isTrue);
    expect(isSmallPicture(1200, 480), isTrue);
    expect(isSmallPicture(500, 500), isFalse);
    expect(isSmallPicture(1000, 1000), isFalse);
  });

  testWidgets('a small picture shows its size and how to get a bigger one', (
    tester,
  ) async {
    await _show(tester, _png(200, 200));
    expect(find.text('200 × 200 · Small'), findsOneWidget);
    expect(find.text('Get a bigger one'), findsOneWidget);
  });

  testWidgets('a big picture only shows its size', (tester) async {
    await _show(tester, _png(600, 600));
    expect(find.text('600 × 600'), findsOneWidget);
    expect(find.text('Get a bigger one'), findsNothing);
  });
}

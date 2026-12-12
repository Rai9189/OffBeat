import 'dart:ui' as ui;

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/models/song.dart';
import 'package:offbeat/providers/database_provider.dart';
import 'package:offbeat/services/storage/database.dart';
import 'package:offbeat/widgets/lyric_share_sheet.dart';

void main() {
  testWidgets('the shared picture has no see-through corners', (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => showLyricShareSheet(
                context,
                song: const Song(path: '/m/a.mp3', title: 'Song', artist: 'A'),
                lines: const ['I wish that I could lie', 'But my mind'],
                start: 0,
              ),
              child: const Text('Share'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Share'));
    await tester.pumpAndSettle();

    // The boundary Share takes the picture of: the keyed one around the
    // card's lines.
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find
          .ancestor(
            of: find.textContaining('I wish that I could lie').last,
            matching: find.byWidgetPredicate(
              (widget) => widget is RepaintBoundary && widget.key is GlobalKey,
            ),
          )
          .first,
    );
    final corner = await tester.runAsync(() async {
      final image = await boundary.toImage();
      final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      return bytes!.getUint8(3); // alpha of the top left pixel
    });

    expect(corner, 255);
  });
}

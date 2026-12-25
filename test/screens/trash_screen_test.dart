import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/models/song.dart';
import 'package:offbeat/providers/trash_provider.dart';
import 'package:offbeat/screens/trash_screen.dart';
import 'package:offbeat/services/storage/trash_repository.dart';

void main() {
  Widget app(List<TrashedSong> songs) => ProviderScope(
    overrides: [
      trashedSongsProvider.overrideWith((ref) => Stream.value(songs)),
    ],
    child: const MaterialApp(home: TrashScreen()),
  );

  TrashedSong song(int id, Duration ago) => (
    id: id,
    song: Song(path: '/music/$id.mp3', title: 'Song $id', size: 3 << 20),
    deletedAt: DateTime.now().subtract(ago),
    hidden: false,
  );

  // A laptop window, a phone, and a phone with big text.
  for (final (size, scale) in [
    (const Size(1500, 900), 1.0),
    (const Size(360, 700), 1.0),
    (const Size(360, 700), 1.6),
  ]) {
    testWidgets('songs, their days and the heading at $size x$scale', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      await tester.pumpWidget(
        app([
          song(1, const Duration(hours: 2)),
          song(2, const Duration(days: 29, hours: 1)),
        ]),
      );
      await tester.pumpAndSettle();
      expect(find.text('2 songs · 6 MB'), findsOneWidget);
      expect(find.textContaining('30 days left'), findsOneWidget);
      expect(find.textContaining('last day'), findsOneWidget);
      // The heading starts where the songs do.
      expect(
        tester.getTopLeft(find.text('2 songs · 6 MB')).dx,
        tester.getTopLeft(find.byType(ListTile).first).dx + 16,
      );
    });
  }

  testWidgets('empty', (tester) async {
    await tester.pumpWidget(app([]));
    await tester.pumpAndSettle();
    expect(find.text('The Trash is empty'), findsOneWidget);
  });
}

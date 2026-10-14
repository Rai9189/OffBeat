import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/app.dart';
import 'package:offbeat/providers/database_provider.dart';
import 'package:offbeat/providers/playback_memory_provider.dart';
import 'package:offbeat/services/storage/database.dart';

void main() {
  testWidgets('app starts on the empty library screen', (tester) async {
    final db = AppDatabase(NativeDatabase.memory());

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          // Needs the real audio player; not available in widget tests.
          playbackMemoryProvider.overrideWithValue(null),
        ],
        child: const OffBeatApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('OffBeat'), findsOneWidget);
    expect(find.text('No music yet'), findsOneWidget);
    expect(find.text('Scan my music'), findsOneWidget);
    expect(find.text('Choose music folder'), findsOneWidget);

    // Unmount and let drift's stream queries close before the test ends.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    await db.close();
  });
}

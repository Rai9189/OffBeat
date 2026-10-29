import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/app.dart';
import 'package:offbeat/providers/database_provider.dart';
import 'package:offbeat/providers/play_count_provider.dart';
import 'package:offbeat/providers/playback_memory_provider.dart';
import 'package:offbeat/services/storage/database.dart';

Future<AppDatabase> pumpApp(WidgetTester tester) async {
  final db = AppDatabase(NativeDatabase.memory());
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        // Needs the real audio player; not available in widget tests.
        playbackMemoryProvider.overrideWithValue(null),
        playCountProvider.overrideWithValue(null),
      ],
      child: const OffBeatApp(),
    ),
  );
  await tester.pumpAndSettle();
  return db;
}

/// Unmounts the app and lets drift's stream queries close before the test
/// ends.
Future<void> closeApp(WidgetTester tester, AppDatabase db) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
  await db.close();
}

void main() {
  testWidgets('app starts on the empty library screen', (tester) async {
    final db = await pumpApp(tester);

    // The page title and the navigation tab.
    expect(find.text('Library'), findsNWidgets(2));
    expect(find.text('No music yet'), findsOneWidget);
    expect(find.text('Scan my music'), findsOneWidget);
    expect(find.text('Choose music folder'), findsOneWidget);
    expect(find.byType(NavigationBar), findsOneWidget);

    await closeApp(tester, db);
  });

  testWidgets('wide windows get a sidebar and Now Playing panel', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final db = await pumpApp(tester);

    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.text('Now Playing'), findsOneWidget);
    expect(find.text('Nothing is playing'), findsOneWidget);

    await closeApp(tester, db);
  });
}

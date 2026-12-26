import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/providers/restore_provider.dart';
import 'package:offbeat/widgets/dialogs.dart';

void main() {
  group('the pairing dialog', () {
    late Completer<void> gone;
    bool? same;

    Future<void> open(WidgetTester tester) async {
      gone = Completer<void>();
      same = null;
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Builder(
              builder: (context) => TextButton(
                onPressed: () async => same = await showPairDialog(
                  context,
                  device: 'LAPTOP',
                  number: '048213',
                  gone: gone.future,
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('048 213'), findsOneWidget);
    }

    testWidgets('takes only an answer', (tester) async {
      await open(tester);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(same, isNull);
      await tester.tap(find.text('Same number'));
      await tester.pumpAndSettle();
      expect(same, isTrue);
    });

    testWidgets('closes when the other side has gone', (tester) async {
      await open(tester);
      gone.complete();
      await tester.pumpAndSettle();
      expect(same, isFalse);
      expect(find.text('048 213'), findsNothing);
    });
  });

  test('a repeat sync says it is up to date', () {
    final message = restoreMessage(
      (
        playlists: 0,
        songs: 0,
        missing: 3,
        favorites: 0,
        plays: 0,
        hidden: const [],
        settings: false,
      ),
      done: 'Synced: got',
      nothing: 'Synced: already up to date',
    );
    expect(message, 'Synced: already up to date · 3 songs not found');
    expect(
      restoreMessage((
        playlists: 0,
        songs: 2,
        missing: 0,
        favorites: 1,
        plays: 0,
        hidden: const [],
        settings: false,
      )),
      'Restored 2 songs in playlists, 1 favorite',
    );
  });
}

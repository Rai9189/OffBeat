import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/providers/restore_provider.dart';
import 'package:offbeat/widgets/dialogs.dart';

void main() {
  testWidgets('a PIN takes 4 digits only and is done at the 4th', (
    tester,
  ) async {
    String? code = 'not yet';
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => code = await showNameDialog(
                context,
                title: 'Code',
                pinLength: 4,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), '12a');
    await tester.pump();
    expect(find.text('12'), findsOneWidget); // the letter is dropped
    expect(code, 'not yet');

    await tester.enterText(find.byType(TextField), '12345');
    await tester.pumpAndSettle();
    expect(code, '1234');
    expect(find.byType(TextField), findsNothing);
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

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offbeat/providers/update_provider.dart';
import 'package:offbeat/widgets/update_dialog.dart';

class _FailedUpdate extends UpdateNotifier {
  @override
  UpdateState build() => UpdateState(
    newer: (
      version: '9.0.0',
      notes: List.filled(20, '- One more thing').join('\n'),
      file: (name: 'a.apk', url: '', bytes: 30 << 20, sha256: ''),
    ),
    trouble:
        "Couldn't get the update. The download didn't match its "
        "published checksum, so it wasn't kept. Try again.",
  );

  @override
  Future<void> later() async {}
}

void main() {
  testWidgets('every button stays in reach on a small screen with big text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 600);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [updateProvider.overrideWith(_FailedUpdate.new)],
        child: MaterialApp(
          home: Consumer(
            builder: (context, ref, _) => TextButton(
              onPressed: () => showUpdate(context, ref),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    for (final button in ['Try again', 'Open its page', 'Later']) {
      expect(find.text(button).hitTestable(), findsOneWidget);
    }
    await tester.tap(find.text('Later'));
    await tester.pumpAndSettle();
    expect(find.text('Try again'), findsNothing);
  });
}

// 0.9.3: the fingerprint prompt only comes up once you've actually come
// back to a locked Nectar, at most once per lock.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';

void main() {
  testWidgets('flicking past a locked Nectar does not ask', (tester) async {
    final (state, _) = await startApp(
      tester,
      book: sampleBook(),
      size: const Size(390, 844),
    );
    await state.setPref('lock', true);
    state.lockNow();
    await tester.pump();
    expect(find.text('Nectar is locked'), findsOneWidget);

    // Gone again before it settles: no prompt, still locked.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump(const Duration(seconds: 2));
    expect(state.autoAsked, isFalse);
    expect(state.locked, isTrue);

    // Back and staying: it asks (once).
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(milliseconds: 300));
    expect(state.autoAsked, isFalse);
    await tester.pump(const Duration(seconds: 1));
    expect(state.autoAsked, isTrue);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pumpAndSettle();
    expect(state.locked, isFalse, reason: 'no screen lock on a test device');
  });

  testWidgets('set to wait: only Unlock asks', (tester) async {
    final (state, _) = await startApp(
      tester,
      book: sampleBook(),
      size: const Size(390, 844),
    );
    await state.setPref('lock', true);
    await state.setPref('unlockAsk', 'tap');
    state.lockNow();
    await tester.pump(const Duration(seconds: 2));
    expect(state.locked, isTrue);
    expect(find.text('Tap Unlock'), findsNothing); // not on a phone host
    await tester.tap(find.byKey(const Key('unlock')));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pumpAndSettle();
    expect(state.locked, isFalse);
  });
}

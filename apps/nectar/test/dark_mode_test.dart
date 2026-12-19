import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nectar/state/app_state.dart';
import 'package:nectar/ui/theme.dart';

import 'helpers.dart';

void main() {
  tearDown(() => NColors.dark = false);

  testWidgets('Settings → Appearance switches to dark and back, keeping an '
      'open form', (tester) async {
    final (state, _) = await startApp(tester, book: sampleBook());
    await state.setPref('lock', false);
    state.unlock();
    expect(state.appearance, 'system');
    state.go(Section.settings);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();
    expect(state.appearance, 'dark');
    expect(NColors.dark, isTrue);
    expect(NColors.ground, const Color(0xFF16181C));
    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold).first);
    expect(
      Theme.of(tester.element(find.byWidget(scaffold))).brightness,
      Brightness.dark,
    );

    // A half-typed entry survives the switch.
    await tester.tap(find.text('Add entry'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('description')), 'Half typed');
    await state.setAppearance('light');
    await tester.pumpAndSettle();
    expect(NColors.dark, isFalse);
    expect(find.text('Half typed'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Match follows the device turning dark', (tester) async {
    final (state, _) = await startApp(tester, book: sampleBook());
    await state.setPref('lock', false);
    state.unlock();
    await tester.pumpAndSettle();
    expect(NColors.dark, isFalse);
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    await tester.pumpAndSettle();
    expect(NColors.dark, isTrue);
  });
}

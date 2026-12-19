// 0.9.6: an (i) opens its explanation on a click or tap, Mac and phone.
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nectar/state/app_state.dart';
import 'package:nectar/ui/info.dart';

import 'helpers.dart';

void main() {
  for (final phone in [false, true]) {
    testWidgets('the (i) on GST and TDS opens and closes (phone: $phone)', (
      tester,
    ) async {
      final (state, _) = await startApp(
        tester,
        book: sampleBook(),
        size: phone ? const Size(390, 844) : const Size(1280, 820),
      );
      await state.setBusinessMode(true);
      state.goBiz(BizSection.tax);
      await tester.pumpAndSettle();
      final title = find.text('Companies with a GST number');
      await tester.scrollUntilVisible(
        title,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      final dot = find.descendant(
        of: find.ancestor(of: title, matching: find.byType(Row)).first,
        matching: find.byType(InfoDot),
      );
      await tester.tap(dot);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('infoBox')), findsOneWidget);
      expect(find.textContaining('registered for GST (has a GSTIN)'), findsOne);
      await tester.tap(find.text('Got it'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('infoBox')), findsNothing);

      if (!phone) {
        // Hovering still shows it without a click.
        final g = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await g.addPointer(location: Offset.zero);
        await g.moveTo(tester.getCenter(dot));
        await tester.pump(const Duration(milliseconds: 600));
        expect(
          find.textContaining('registered for GST (has a GSTIN)'),
          findsOne,
        );
        await g.removePointer();
        await tester.pumpAndSettle(const Duration(seconds: 9));
      }
    });
  }
}

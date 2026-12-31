// The receipt form's tax line: what to do when empty, the sum when filled.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nectar/ui/business/forms.dart';
import 'package:nectar/ui/format.dart';
import 'package:nectar_core/nectar_core.dart';

import 'business_app_test.dart' show bookWithBusiness;
import 'helpers.dart';

void main() {
  testWidgets('invoice before GST: worked out when empty, a sum when typed', (
    tester,
  ) async {
    final (state, _) = await startApp(
      tester,
      book: bookWithBusiness(),
      size: const Size(1280, 1400),
    );
    showReceiptEditor(
      tester.element(find.byType(Scaffold).first),
      state,
      projectId: 'proj-p1',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tax details'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Left empty'), findsNothing);
    expect(
      find.textContaining('Leave this empty and Nectar works it out from'),
      findsOneWidget,
    );

    // Your example: 1,52,280 in, 18% GST, 10% TDS. No account picked yet.
    await tester.enterText(find.byKey(const Key('receiptAmount')), '152280');
    await tester.pumpAndSettle();
    expect(
      find.textContaining(
        'Leave this empty and Nectar works it out: ${moneyExact(rupeesToPaise(141000))}',
      ),
      findsOneWidget,
    );

    await tester.enterText(
      find.widgetWithText(TextField, 'Invoice amount before GST'),
      '141000',
    );
    await tester.pumpAndSettle();
    expect(
      find.textContaining(
        '= ${moneyExact(rupeesToPaise(152280))}, the same as received',
      ),
      findsOneWidget,
    );

    await tester.enterText(
      find.widgetWithText(TextField, 'Invoice amount before GST'),
      '140000',
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('more came in than that'), findsOneWidget);
  });
}

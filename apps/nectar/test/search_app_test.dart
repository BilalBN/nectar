import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nectar/state/app_state.dart';

import 'helpers.dart';

void main() {
  testWidgets('ledger search: exact first, then what you might have meant', (
    tester,
  ) async {
    final (state, _) = await startApp(tester, book: sampleBook());
    state.go(Section.ledger);
    await tester.pumpAndSettle();
    // "petrl" is a typo; "food" isn't written anywhere but is a category.
    await tester.enterText(find.byKey(const Key('search')), 'petrl');
    await tester.pumpAndSettle();
    expect(find.text('Petrol i20'), findsOneWidget);
    expect(find.text('Might be what you meant'), findsOneWidget);
    expect(find.text('Close to "Petrol"'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('search')), 'food 190');
    await tester.pumpAndSettle();
    expect(find.text('Office snacks'), findsOneWidget);
    expect(find.text('Lunch – Instamart'), findsNothing);
    expect(find.byKey(const Key('understood-₹190')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('search everything opens from the top bar', (tester) async {
    final (state, _) = await startApp(tester, book: sampleBook());
    await tester.tap(find.byKey(const Key('openSearch')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('globalSearch')), 'gemini');
    await tester.pumpAndSettle();
    expect(find.text('Google Gemini'), findsOneWidget);
    await tester.tap(find.text('Google Gemini'));
    await tester.pumpAndSettle();
    expect(state.page, Section.ledger);
    expect(tester.takeException(), isNull);
  });
}

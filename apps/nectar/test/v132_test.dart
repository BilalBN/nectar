// 1.3.2: each card takes a statement PDF and a saved statement password.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nectar/platform/statement_passwords.dart';
import 'package:nectar/state/app_state.dart';

import 'helpers.dart';

void main() {
  setUp(() => StatementPasswords.memoryForTests = {});
  tearDown(() => StatementPasswords.memoryForTests = null);

  testWidgets('a card: set its statement password, change it, forget it', (
    tester,
  ) async {
    final (state, _) = await startApp(
      tester,
      book: sampleBook(),
      size: const Size(1280, 1600),
    );
    state.go(Section.cards);
    await tester.pumpAndSettle();
    const id = 'acc-hdfc-rupay-cc';
    expect(find.byKey(const Key('statementPdf')), findsOneWidget);
    expect(find.byKey(const Key('statementPdf-$id')), findsOneWidget);
    final pw = find.byKey(const Key('statementPassword-$id'));
    expect(
      find.descendant(of: pw, matching: find.text('Set statement password')),
      findsOneWidget,
    );

    await tester.tap(pw);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('cardPasswordField')),
      'bila0101',
    );
    await tester.tap(find.byKey(const Key('saveCardPassword')));
    await tester.pumpAndSettle();
    expect(StatementPasswords.memoryForTests, {id: 'bila0101'});
    expect(
      find.descendant(of: pw, matching: find.text('Password saved')),
      findsOneWidget,
    );
    expect(find.text('bila0101'), findsNothing, reason: 'never shown');

    // Saving an empty box keeps the old one.
    await tester.tap(pw);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('saveCardPassword')));
    await tester.pumpAndSettle();
    expect(StatementPasswords.memoryForTests, {id: 'bila0101'});

    await tester.tap(pw);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('forgetCardPassword')));
    await tester.pumpAndSettle();
    expect(StatementPasswords.memoryForTests, isEmpty);
    expect(
      find.descendant(of: pw, matching: find.text('Set statement password')),
      findsOneWidget,
    );
  });
}

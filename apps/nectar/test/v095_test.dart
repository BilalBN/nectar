// 0.9.5: Dues: tap a person to see every entry with them.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nectar/state/app_state.dart';
import 'package:nectar/ui/format.dart';
import 'package:nectar_core/nectar_core.dart';

import 'helpers.dart';

Txn entry(String id, TxnType type, num rupees, int day, String what) => Txn(
  id: id,
  date: DateTime.utc(2026, 11, day),
  type: type,
  amount: rupeesToPaise(rupees),
  accountId: 'acc-hdfc-bank',
  description: what,
  partyId: 'party-sajan',
);

void main() {
  for (final phone in [false, true]) {
    testWidgets('a person\'s entries add up to their dues (phone: $phone)', (
      tester,
    ) async {
      final b = sampleBook()
        ..txns.addAll([
          entry('l1', TxnType.lent, 5000, 2, 'Lent for rent'),
          entry('g1', TxnType.gotBack, 2000, 9, 'Paid part back'),
          entry('b1', TxnType.borrowed, 300, 12, 'Took cash for lunch'),
        ]);
      final (state, _) = await startApp(
        tester,
        book: b,
        size: phone ? const Size(390, 844) : const Size(1280, 820),
      );
      state.go(Section.dues);
      await tester.pumpAndSettle();
      final net = state.ledger.due('party-sajan').net;
      await tester.tap(find.byKey(const Key('party-party-sajan')));
      await tester.pumpAndSettle();

      expect(find.text('Sajan'), findsWidgets);
      final count = state.ledger.dueLines('party-sajan').length;
      expect(count, greaterThanOrEqualTo(3));
      expect(find.textContaining('$count entries'), findsOneWidget);
      // Newest first; the top line's balance is today's dues.
      final lines = find.byKey(const Key('dueLine-b1'));
      expect(lines, findsOneWidget);
      expect(find.text('-${moneyExact(rupeesToPaise(300))}'), findsOneWidget);
      expect(find.text('+${moneyExact(rupeesToPaise(5000))}'), findsOneWidget);
      expect(find.text('Owes me ${moneyExact(net)}'), findsWidgets);
      expect(
        tester.getTopLeft(find.byKey(const Key('dueLine-b1'))).dy,
        lessThan(tester.getTopLeft(find.byKey(const Key('dueLine-l1'))).dy),
      );

      // An entry opens to change it.
      await tester.tap(find.text('Paid part back'));
      await tester.pumpAndSettle();
      expect(find.text('Edit entry'), findsOneWidget);
      Navigator.of(tester.element(find.text('Edit entry'))).pop();
      await tester.pumpAndSettle();

      // Rename and opening amounts are under Edit.
      await tester.tap(find.byKey(const Key('editParty')));
      await tester.pumpAndSettle();
      expect(find.textContaining('pening'), findsWidgets);
    });
  }
}

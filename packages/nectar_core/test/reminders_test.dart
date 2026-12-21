import 'package:nectar_core/nectar_core.dart';
import 'package:test/test.dart';

void main() {
  NectarBook book() =>
      NectarBook(
          startDate: DateTime.utc(2026, 10),
          accounts: [
            Account(id: 'hdfc', name: 'HDFC Bank', kind: AccountKind.bank),
          ],
        )
        ..recurring.add(
          Recurring(
            id: 'emi',
            name: 'Sajan EMI',
            matchWords: const [],
            amount: rupeesToPaise(11565),
            dayOfMonth: 7,
            accountId: 'hdfc',
            type: TxnType.expense,
            category: 'EMI and Loan',
          ),
        );

  test('the day before and on the day, at 9, still to come', () {
    final r = paymentReminders(book(), DateTime(2026, 12, 5, 10));
    expect(
      [for (final x in r) x.at],
      [DateTime(2026, 12, 6, 9), DateTime(2026, 12, 7, 9)],
    );
    expect(r.first.title, 'Sajan EMI due tomorrow');
    expect(r[1].title, 'Sajan EMI due today');
    expect(r.first.body, '₹11,565 · from HDFC Bank');
    // Same payment, same day: same id, so it's replaced, not doubled.
    final again = paymentReminders(book(), DateTime(2026, 12, 5, 11));
    expect(again.first.id, r.first.id);
    expect(r.map((x) => x.id).toSet().length, r.length);
    // On the morning itself, only what's still ahead.
    final today = paymentReminders(book(), DateTime(2026, 12, 7, 8));
    expect(today.first.at, DateTime(2026, 12, 7, 9));
  });

  test('paid this month: no reminder for it', () {
    final b = book()
      ..txns.add(
        Txn(
          id: 'p',
          date: DateTime.utc(2026, 12, 4),
          type: TxnType.expense,
          amount: rupeesToPaise(11565),
          accountId: 'hdfc',
          description: 'Sajan EMI',
          category: 'EMI and Loan',
        ),
      );
    final r = paymentReminders(b, DateTime(2026, 12, 5, 10));
    expect(
      [for (final x in r) x.at],
      [DateTime(2027, 1, 6, 9), DateTime(2027, 1, 7, 9)],
    );
  });
}

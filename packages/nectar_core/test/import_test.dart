import 'package:excel/excel.dart';
import 'package:nectar_core/nectar_core.dart';
import 'package:test/test.dart';

/// Builds a small workbook with the same tab layout as the real
/// Personal Finance sheet.
List<int> buildWorkbook() {
  final x = Excel.createExcel();
  void put(String tab, int row, List<Object?> values) {
    final s = x[tab];
    for (var c = 0; c < values.length; c++) {
      final v = values[c];
      final cell = s.cell(
        CellIndex.indexByColumnRow(columnIndex: c, rowIndex: row),
      );
      cell.value = switch (v) {
        null => null,
        int() => IntCellValue(v),
        double() => DoubleCellValue(v),
        DateTime() => DateCellValue(year: v.year, month: v.month, day: v.day),
        Formula(:final f) => FormulaCellValue(f),
        _ => TextCellValue(v.toString()),
      };
    }
  }

  put('Accounts', 0, ['Start Date', DateTime(2026, 10, 1)]);
  put('Accounts', 2, [
    'Account',
    'Type',
    'Opening Balance',
    'Money In',
    'Money Out',
    'Current Balance',
    'Actual Balance',
    'Difference',
    'Status',
    'Card Limit',
    'Statement Day',
    'Due Day',
  ]);
  put('Accounts', 3, ['HDFC Bank', 'Bank', 10000]);
  put('Accounts', 4, [
    'HDFC RuPay CC',
    'Credit Card',
    2000.5,
    null,
    null,
    Formula('IF(A5="","",1)'),
    null,
    null,
    null,
    50000,
    13,
    2,
  ]);
  put('Accounts', 5, ['Cash', 'Cash', 500]);
  put('Accounts', 7, ['Money Held', 'Bank, Wallet, Cash']);

  put('Log', 0, [
    'Date',
    'Type',
    'Description',
    'Amount',
    'Account',
    'Category',
    'Entity',
    'Reimbursable',
    'Party',
    'To Account',
    'Notes',
  ]);
  put('Log', 1, [
    DateTime(2026, 10, 2),
    'Expense',
    'Lunch',
    240,
    'HDFC RuPay CC',
    'Food and Dining',
    'Personal',
  ]);
  put('Log', 2, [
    DateTime(2026, 10, 3),
    'Expense',
    'Team lunch',
    Formula('240+390'),
    'HDFC Bank',
    'Food and Dining',
    'CAX',
    'To Claim',
  ]);
  put('Log', 3, [
    DateTime(2026, 10, 4),
    'Transfer',
    'Card bill',
    1000,
    'HDFC Bank',
    null,
    null,
    null,
    null,
    'HDFC RuPay CC',
  ]);
  put('Log', 4, [
    DateTime(2026, 10, 5),
    'Lent',
    'To Sajan',
    700,
    'HDFC Bank',
    null,
    null,
    null,
    'Sajan ',
  ]);
  put('Log', 5, [
    DateTime(2026, 10, 6),
    'Transfer',
    'Missing to',
    50,
    'HDFC Bank',
  ]);
  put('Log', 6, [
    DateTime(2026, 10, 7),
    'Expense',
    'Typo account',
    50,
    'HDFC bnak',
  ]);

  put('Dues', 0, [
    'Party',
    'Kind',
    'Linked Account',
    'Opening They Owe',
    'Opening I Owe',
  ]);
  put('Dues', 1, ['Sajan', 'Person', null, Formula('100+200')]);
  put('Dues', 2, ['CAX', 'Company']);
  put('Dues', 10, ['Others Owe Me']);

  put('Plan', 0, ['Monthly Limit', 60000]);
  put('Plan', 2, [
    'Category',
    'Limit',
    null,
    'Recurring Payment',
    'Match Word',
    'Amount',
    'Day',
    'Account',
    'Type',
    'Category',
    'Entity',
  ]);
  put('Plan', 3, [
    'Food and Dining',
    8000,
    null,
    'SIP',
    'SIP',
    4500,
    1,
    'HDFC Bank',
    'Expense',
    'Investment and SIP',
    'Personal',
  ]);

  put('Lists', 0, ['Types', 'Entities', 'Categories']);
  put('Lists', 1, ['Expense', 'Personal', 'Food and Dining']);
  put('Lists', 2, ['Income', 'CAX', 'Investment and SIP']);
  return x.encode()!;
}

class Formula {
  Formula(this.f);
  final String f;
}

void main() {
  final imp = PersonalSheetImport.fromXlsx(buildWorkbook());

  test('reads the start date, accounts and card details', () {
    expect(imp.startDate, DateTime.utc(2026, 10, 1));
    expect(imp.accounts.map((a) => a.name), [
      'HDFC Bank',
      'HDFC RuPay CC',
      'Cash',
    ]);
    final card = imp.accounts[1];
    expect(card.isCard, isTrue);
    expect(card.openingBalance, 200050);
    expect(card.cardLimit, rupeesToPaise(50000));
    expect(card.statementDay, 13);
    expect(card.dueDay, 2);
  });

  test('imports good rows and holds back bad ones for review', () {
    expect(imp.txns, hasLength(4));
    expect(imp.problems.map((p) => p.ref), ['Log!6', 'Log!7']);
    expect(imp.problems.first.issues.single.field, 'toAccount');
    expect(imp.problems.last.issues.single.field, 'account');
  });

  test('typed sums in cells are worked out', () {
    final team = imp.txns.firstWhere((t) => t.description == 'Team lunch');
    expect(team.amount, rupeesToPaise(630));
    expect(team.claim, Claim.toClaim);
    expect(
      imp.parties.firstWhere((p) => p.name == 'Sajan').openingTheyOwe,
      rupeesToPaise(300),
    );
  });

  test('party names match despite trailing spaces; total rows are skipped', () {
    expect(imp.parties.map((p) => p.name), ['Sajan', 'CAX']);
    final lent = imp.txns.firstWhere((t) => t.type == TxnType.lent);
    expect(lent.partyId, 'party-sajan');
  });

  test('keeps the sheet row for two-way sync', () {
    expect(imp.txns.first.sheetRef, 'Log!2');
  });

  test('reads limits, recurring payments and lists', () {
    expect(imp.monthlyLimit, rupeesToPaise(60000));
    expect(imp.recurring.single.matchWords, ['SIP']);
    expect(imp.recurring.single.amount, rupeesToPaise(4500));
    expect(
      imp.categories
          .firstWhere((c) => c.name == 'Food and Dining')
          .monthlyLimit,
      rupeesToPaise(8000),
    );
    expect(imp.entities, ['Personal', 'CAX']);
  });

  test('balances from the import', () {
    final l = Ledger(
      accounts: imp.accounts,
      parties: imp.parties,
      txns: imp.txns,
      startDate: imp.startDate,
    );
    expect(l.balance('acc-hdfc-bank'), rupeesToPaise(10000 - 630 - 1000 - 700));
    expect(l.cardOwed('acc-hdfc-rupay-cc'), rupeesToPaise(2000.5 + 240 - 1000));
    expect(l.due('party-sajan').net, rupeesToPaise(300 + 700));
    expect(l.due('party-cax').net, rupeesToPaise(630));
  });

  test('a workbook without the expected tabs is rejected clearly', () {
    final empty = Excel.createExcel().encode()!;
    expect(
      () => PersonalSheetImport.fromXlsx(empty),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          'message',
          contains('Accounts'),
        ),
      ),
    );
  });
}

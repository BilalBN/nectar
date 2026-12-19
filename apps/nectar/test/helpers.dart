import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nectar/main.dart';
import 'package:nectar/state/app_state.dart';
import 'package:nectar/state/store.dart';
import 'package:nectar_core/nectar_core.dart';

/// Thursday 26 Nov 2026, the date the tests run "on".
DateTime testToday() => DateTime.utc(2026, 11, 26, 18);

DateTime d(int day, [int month = 11]) => DateTime.utc(2026, month, day);

/// A made-up book shaped like a real one.
NectarBook sampleBook() {
  final hdfc = Account(
    id: 'acc-hdfc-bank',
    name: 'HDFC Bank',
    kind: AccountKind.bank,
    aliases: ['Bilal - HDFC Savings'],
    openingBalance: rupeesToPaise(50000),
  );
  final rupay = Account(
    id: 'acc-hdfc-rupay-cc',
    name: 'HDFC RuPay CC',
    kind: AccountKind.creditCard,
    openingBalance: rupeesToPaise(5000),
    cardLimit: rupeesToPaise(100000),
    statementDay: 13,
    dueDay: 2,
  );
  final octane = Account(
    id: 'acc-sbi-octane-cc',
    name: 'SBI Octane CC',
    kind: AccountKind.creditCard,
    cardLimit: rupeesToPaise(60000),
    statementDay: 13,
    dueDay: 2,
  );
  final phonepe = Account(
    id: 'acc-phonepe-wallet',
    name: 'PhonePe Wallet',
    kind: AccountKind.wallet,
  );
  final sajan = Party(id: 'party-sajan', name: 'Sajan');
  final cax = Party(id: 'party-cax', name: 'CAX', kind: PartyKind.company);
  var n = 0;
  Txn t(
    TxnType type,
    num rupees,
    Account a,
    DateTime date,
    String desc, {
    String? category,
    String entity = 'Personal',
    Account? to,
    Claim claim = Claim.none,
    Party? party,
  }) => Txn(
    id: 'tx${n++}',
    date: date,
    type: type,
    amount: rupeesToPaise(rupees),
    accountId: a.id,
    toAccountId: to?.id,
    description: desc,
    category: category,
    entity: type == TxnType.transfer ? null : entity,
    claim: claim,
    partyId: party?.id,
  );
  return NectarBook(
    startDate: d(1, 10),
    monthlyLimit: rupeesToPaise(60000),
    entities: ['Personal', 'CAX', 'C4B', 'Antcep'],
    categories: [
      Category('Food and Dining'),
      Category('Fuel'),
      Category('Software and Subscriptions'),
      Category('EMI and Loan'),
    ],
    accounts: [hdfc, rupay, octane, phonepe],
    parties: [sajan, cax],
    recurring: [
      Recurring(
        id: 'rec-emi',
        name: 'EMI i20',
        matchWords: ['EMI i20'],
        amount: rupeesToPaise(16100),
        dayOfMonth: 7,
        accountId: hdfc.id,
        type: TxnType.expense,
        category: 'EMI and Loan',
        entity: 'Personal',
      ),
    ],
    txns: [
      t(
        TxnType.expense,
        369,
        rupay,
        d(25),
        'Lunch – Instamart',
        category: 'Food and Dining',
      ),
      t(
        TxnType.expense,
        190,
        rupay,
        d(25),
        'Office snacks',
        category: 'Food and Dining',
        entity: 'CAX',
        claim: Claim.toClaim,
      ),
      t(
        TxnType.expense,
        489,
        octane,
        d(20),
        'Google Gemini',
        category: 'Software and Subscriptions',
        entity: 'C4B',
        claim: Claim.toClaim,
      ),
      t(TxnType.expense, 2289, octane, d(10), 'Petrol i20', category: 'Fuel'),
      t(TxnType.transfer, 4000, hdfc, d(5), 'PhonePe top up', to: phonepe),
      t(TxnType.lent, 2000, hdfc, d(3), 'Sajan EMI', party: sajan),
    ],
    review: [
      ReviewItem(
        id: 'review-1',
        raw: RawEntry(
          date: d(6),
          type: 'Transfer',
          amount: 50,
          account: 'HDFC Bank',
          description: 'Moved to wallet',
          ref: 'Log!42',
        ),
        issues: [const Issue('toAccount', 'A transfer needs a "to" account')],
      ),
    ],
  );
}

/// Starts the app on a 1280×820 window with [book] (or none) in memory.
Future<(AppState, MemoryStore)> startApp(
  WidgetTester tester, {
  NectarBook? book,
  Size size = const Size(1280, 820),
  ApiFactory? api,
  Directory? filesDir,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final store = MemoryStore(book);
  final state = AppState(
    store,
    clock: testToday,
    autoSync: false,
    api: api,
    filesDir: filesDir,
  );
  await state.load();
  await tester.pumpWidget(NectarApp(state: state));
  await tester.pumpAndSettle();
  return (state, store);
}

/// Loads Roboto so screenshots show real text instead of boxes.
Future<void> loadFonts() async {
  final dir =
      '${Platform.environment['FLUTTER_ROOT'] ?? '/opt/sdk/flutter'}'
      '/bin/cache/artifacts/material_fonts';
  final roboto = FontLoader('Roboto');
  for (final w in ['Regular', 'Medium', 'Bold']) {
    final f = File('$dir/Roboto-$w.ttf');
    if (f.existsSync()) {
      roboto.addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
    }
  }
  await roboto.load();
  final icons = File('$dir/MaterialIcons-Regular.otf');
  if (icons.existsSync()) {
    final l = FontLoader('MaterialIcons')
      ..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())));
    await l.load();
  }
}

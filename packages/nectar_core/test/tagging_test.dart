import 'package:nectar_core/nectar_core.dart';
import 'package:test/test.dart';

Paise r(num rupees) => rupeesToPaise(rupees);
DateTime d(int month, int day) => DateTime.utc(2026, month, day);

/// IBM-007 with Mahesh, HCL-001 with Sreehari, PDS-006 with Jibin; the
/// tracker paid Mahesh 40k + 10k from your HDFC account.
NectarBook sample() {
  final book = NectarBook(
    startDate: d(9, 1),
    accounts: [Account(id: 'hdfc', name: 'HDFC', kind: AccountKind.bank)],
    parties: [Party(id: 'p-sree', name: 'Sreehari')],
  );
  final b = book.business;
  b.accounts.addAll([
    BizAccount(id: 'bacc-hdfc', name: 'Bilal - HDFC', ledgerAccountId: 'hdfc'),
    BizAccount(id: 'bacc-ant', name: 'Antcep - Current'),
  ]);
  b.projects.addAll([
    Project(
      id: 'ibm',
      code: 'IBM-007',
      name: 'Kiosk',
      company: 'Antcep',
      status: ProjectStatus.inProgress,
      start: d(10, 1),
    ),
    Project(
      id: 'hcl',
      code: 'HCL-001',
      name: 'Museum',
      company: 'Gridnova',
      status: ProjectStatus.inProgress,
      start: d(9, 15),
    ),
    Project(
      id: 'pds',
      code: 'PDS-006',
      name: 'Portal',
      company: 'Gridnova',
      status: ProjectStatus.inProgress,
    ),
  ]);
  b.vendors.addAll([
    Vendor(id: 'mahesh', name: 'Mahesh'),
    Vendor(id: 'sree', name: 'Sreehari'),
  ]);
  b.lines.addAll([
    CostLine(
      id: 'l-ibm',
      projectId: 'ibm',
      item: 'Build',
      vendorId: 'mahesh',
      status: LineStatus.approved,
      cost: r(50000),
    ),
    CostLine(
      id: 'l-hcl',
      projectId: 'hcl',
      item: 'PM',
      vendorId: 'sree',
      status: LineStatus.approved,
      cost: r(60000),
    ),
  ]);
  b.payments.addAll([
    VendorPayment(
      id: 'vp1',
      projectId: 'ibm',
      date: d(10, 19),
      vendorId: 'mahesh',
      lineId: 'l-ibm',
      base: r(40000),
      accountId: 'bacc-hdfc',
    ),
    VendorPayment(
      id: 'vp2',
      projectId: 'ibm',
      date: d(11, 25),
      vendorId: 'mahesh',
      lineId: 'l-ibm',
      base: r(10000),
      accountId: 'bacc-hdfc',
    ),
  ]);
  Txn t(String id, DateTime date, num amount, String what, {TxnType? type}) =>
      Txn(
        id: id,
        date: date,
        type: type ?? TxnType.expense,
        amount: r(amount),
        accountId: 'hdfc',
        description: what,
        partyId: type == TxnType.lent ? 'p-sree' : null,
      );
  book.txns.addAll([
    t('m1', d(10, 19), 15000, 'Mahesh IBM'),
    t('m2', d(11, 13), 25000, 'Paid Mahesh'),
    t('s1', d(10, 4), 20000, 'Sreehari SBCE Lending', type: TxnType.lent),
    t('food', d(10, 5), 300, 'Lunch'),
    Txn(
      id: 'j1',
      date: d(11, 5),
      type: TxnType.expense,
      amount: r(3500),
      accountId: 'hdfc',
      description: 'PDS Jibin Payment',
      category: businessCategory,
    ),
  ]);
  return book;
}

void main() {
  test('a tag survives saving and loading', () {
    const tag = BizTag(
      kind: BizTagKind.vendorPayment,
      projectId: 'ibm',
      vendorId: 'mahesh',
      lineId: 'l-ibm',
      gstPct: 0.18,
      tdsPct: 0.1,
      wasType: TxnType.lent,
    );
    final t = Txn(
      id: 'x',
      date: d(10, 1),
      type: TxnType.expense,
      amount: r(1000),
      accountId: 'hdfc',
      business: tag,
    );
    final back = txnFromJson(txnToJson(t)).business!;
    expect(back.kind, BizTagKind.vendorPayment);
    expect(back.lineId, 'l-ibm');
    expect(back.tdsPct, 0.1);
    expect(back.wasType, TxnType.lent);
  });

  test('base from what left the bank', () {
    // 10,000 + 18% GST - 10% TDS = 10,800.
    expect(baseFromNet(r(10800), 0.18, 0.1), r(10000));
    expect(baseFromNet(r(5000), 0, 0), r(5000));
  });

  test('Mahesh: 15k + 25k in the bank against 50k in the tracker', () {
    final book = sample();
    final groups = settleGroups(book);
    expect(groups, hasLength(1));
    final g = groups.single;
    expect(g.title, 'Mahesh · IBM-007');
    expect(g.sheetTotal, r(50000));
    expect(g.exact, isNull);
    expect(g.bank.map((t) => t.id), ['m1', 'm2']);
    expect(g.gap, r(10000));

    // Use the bank's payments: the tracker's two records go, the bank
    // entries carry the tag, and the business side reads 40k paid.
    applySettle(book, planSettle(book, g));
    expect(book.business.payments, isEmpty);
    final m1 = book.txns.firstWhere((t) => t.id == 'm1');
    expect(m1.business!.vendorId, 'mahesh');
    expect(m1.business!.lineId, 'l-ibm');
    final eff = effectiveBusiness(book);
    final f = BusinessFigures.of(eff);
    expect(f.vendors['mahesh']!.paid, r(40000));
    expect(eff.payments.map((p) => p.accountId).toSet(), {'ledger:hdfc'});
    expect(settleGroups(book), isEmpty);
  });

  test('the missing part can become one new ledger entry', () {
    final book = sample();
    final g = settleGroups(book).single;
    final plan = planSettle(book, g, addMissing: true, newId: () => 'new');
    expect(plan.added!.amount, r(10000));
    expect(plan.added!.accountId, 'hdfc');
    expect(plan.added!.claim, Claim.toClaim);
    applySettle(book, plan);
    final f = BusinessFigures.of(effectiveBusiness(book));
    expect(f.vendors['mahesh']!.paid, r(50000));
  });

  test('an exact match settles without a gap', () {
    final book = sample();
    book.business.payments.removeWhere((p) => p.id == 'vp2');
    final g = settleGroups(book).single;
    expect(g.exact!.map((t) => t.id).toSet(), {'m1', 'm2'});
    expect(g.gap, 0);
  });

  test('links you approved in 0.4 convert by themselves', () {
    final book = sample();
    final b = book.business;
    b.payments
      ..removeWhere((p) => p.id == 'vp2')
      ..[0] = b.payments[0].copyWith(ledgerTxnIds: ['m1', 'm2']);
    final g = settleGroups(book).single;
    expect(g.alreadyLinked, isTrue);
  });

  test('looks like business: Lent to a vendor, a business category', () {
    final book = sample();
    final s = untaggedBusiness(book);
    final ids = s.map((x) => x.txn.id).toList();
    expect(ids, containsAll(['s1', 'j1', 'm1', 'm2']));
    expect(ids, isNot(contains('food')));
    final sree = s.firstWhere((x) => x.txn.id == 's1');
    expect(sree.guess.vendorId, 'sree');
    expect(sree.guess.projectId, 'hcl');
    expect(sree.guess.lineId, 'l-hcl');
    expect(sree.reason, contains('Lent'));
    final jibin = s.firstWhere((x) => x.txn.id == 'j1');
    expect(jibin.guess.projectId, 'pds');
    expect(jibin.newVendor, 'Jibin');
    expect(jibin.guess.kind, BizTagKind.vendorPayment);

    // Entries a settle group will handle are left out.
    final busy = {
      for (final g in settleGroups(book)) ...g.bank.map((t) => t.id),
    };
    expect(
      untaggedBusiness(book, exclude: busy).map((x) => x.txn.id),
      isNot(contains('m1')),
    );
  });

  test('"This was for business" on a Lent entry, and back', () {
    final book = sample();
    final s1 = book.txns.firstWhere((t) => t.id == 's1');
    final tagged = withBizTag(
      s1,
      const BizTag(
        kind: BizTagKind.vendorPayment,
        projectId: 'hcl',
        vendorId: 'sree',
        lineId: 'l-hcl',
      ),
    );
    expect(tagged.type, TxnType.expense);
    expect(tagged.business!.wasType, TxnType.lent);
    book.txns[book.txns.indexOf(s1)] = tagged;
    final f = BusinessFigures.of(effectiveBusiness(book));
    expect(f.vendors['sree']!.paid, r(20000));

    final back = withoutBizTag(tagged);
    expect(back.type, TxnType.lent);
    expect(back.business, isNull);
  });

  test('a payment before the work is set up is an advance', () {
    final book = sample();
    book.txns.add(
      withBizTag(
        Txn(
          id: 'adv',
          date: d(11, 1),
          type: TxnType.expense,
          amount: r(5000),
          accountId: 'hdfc',
          description: 'Mahesh advance',
        ),
        const BizTag(kind: BizTagKind.vendorPayment, vendorId: 'mahesh'),
      ),
    );
    final f = BusinessFigures.of(effectiveBusiness(book));
    expect(f.vendors['mahesh']!.advances, r(5000));
  });

  test('your own accounts show once on the business side', () {
    final book = sample();
    final eff = effectiveBusiness(book);
    final names = eff.accounts.map((a) => a.id).toList();
    expect(names, contains('ledger:hdfc'));
    expect(names, contains('bacc-ant'));
    expect(names, isNot(contains('bacc-hdfc')));
    // The tracker's payments now point at the ledger account.
    expect(eff.payments.first.accountId, 'ledger:hdfc');
  });

  test('lunch or a cab on project work is a project expense', () {
    final book = sample();
    book.txns.add(
      Txn(
        id: 'food',
        date: d(11, 20),
        type: TxnType.expense,
        amount: r(300),
        accountId: 'hdfc',
        description: 'Lunch at the Kiosk site',
        category: 'Food',
      ),
    );
    final x = untaggedBusiness(book).firstWhere((x) => x.txn.id == 'food');
    expect(x.guess.kind, BizTagKind.expense);
    expect(x.guess.projectId, 'ibm');
  });

  test('you are never your own vendor', () {
    final book = NectarBook(
      startDate: d(9, 1),
      accounts: [Account(id: 'hdfc', name: 'HDFC', kind: AccountKind.bank)],
      ownerNames: ['Bilal'],
    );
    final b = book.business;
    b.projects.add(
      Project(
        id: 'ibm',
        code: 'IBM-007',
        name: 'Kiosk',
        status: ProjectStatus.inProgress,
        start: d(10, 1),
      ),
    );
    b.vendors.add(Vendor(id: 'me', name: 'Bilal'));
    b.lines.add(
      CostLine(
        id: 'l',
        projectId: 'ibm',
        item: 'Wayfinder screens',
        vendorId: 'me',
        status: LineStatus.approved,
        cost: r(1000),
      ),
    );
    book.txns.add(
      Txn(
        id: 't',
        date: d(11, 2),
        type: TxnType.expense,
        amount: r(900),
        accountId: 'hdfc',
        description: 'Wayfinder screens printing',
      ),
    );
    expect(
      untaggedBusiness(book).where((x) => x.guess.vendorId == 'me'),
      isEmpty,
    );
  });
}

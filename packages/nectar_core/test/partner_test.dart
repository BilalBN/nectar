import 'package:nectar_core/nectar_core.dart';
import 'package:test/test.dart';

Paise r(num x) => rupeesToPaise(x);
DateTime d(int m, int day) => DateTime.utc(2026, m, day);

NectarBook sample({PartnerFee fee = const PartnerFee.none()}) {
  final book = NectarBook(
    startDate: d(9, 1),
    accounts: [Account(id: 'hdfc', name: 'HDFC Bank', kind: AccountKind.bank)],
  );
  final b = book.business;
  b.partners['antcep'] = const PartnerTerms(company: 'Antcep');
  b.gstRegistered.add('Antcep');
  b.accounts.add(
    BizAccount(
      id: 'bacc-ant',
      name: 'Antcep - Current',
      ownership: Ownership.company,
    ),
  );
  b.projects.add(
    Project(
      id: 'p1',
      code: 'P-001',
      name: 'Museum',
      company: 'Antcep',
      client: 'CAX',
      status: ProjectStatus.inProgress,
      clientGstPct: 0.18,
      tdsPct: 0.10,
      fee: fee,
    ),
  );
  b.vendors.add(Vendor(id: 'v', name: 'Studio', defaultTdsPct: 0.1));
  b.lines.add(
    CostLine(
      id: 'l',
      projectId: 'p1',
      item: 'Build',
      vendorId: 'v',
      status: LineStatus.approved,
      cost: r(40000),
      vendorGstPct: 0.18,
      markupPct: 1.5,
    ),
  );
  // Client pays half: 50,000 + 18% GST - 10% TDS = 54,000.
  b.receipts.add(
    ClientReceipt(
      id: 'rc',
      projectId: 'p1',
      date: d(10, 1),
      amount: r(54000),
      accountId: 'bacc-ant',
      invoiceBase: r(50000),
      gstPct: 0.18,
      tdsPct: 0.1,
    ),
  );
  // Antcep pays the vendor 20,000 + 18% GST - 10% TDS = 21,600.
  b.payments.add(
    VendorPayment(
      id: 'vp',
      projectId: 'p1',
      date: d(10, 5),
      vendorId: 'v',
      lineId: 'l',
      base: r(20000),
      gstPct: 0.18,
      tdsPct: 0.1,
      accountId: 'bacc-ant',
    ),
  );
  return book;
}

void main() {
  test('what Antcep holds for you, and what it can pay now', () {
    final s = partnerStatement(sample(), 'Antcep');
    expect(s.received, r(54000));
    expect(s.clientTds, r(5000));
    expect(s.gstCollected, r(9000));
    expect(s.paidVendors, r(21600));
    expect(s.vendorTds, r(2000));
    expect(s.vendorGst, r(3600));
    // 54,000 - 21,600 - 2,000 TDS to deposit - (9,000 - 3,600) GST to pay.
    expect(s.balance, r(25000));
    // The 3,600 GST credit waits for Antcep's return.
    expect(s.availableNow, r(21400));
  });

  test('a fee follows what has been collected', () {
    final s = partnerStatement(
      sample(fee: const PartnerFee.percent(0.05)),
      'Antcep',
    );
    final p = s.projects.single;
    expect(p.fee, r(5000)); // 5% of 1,00,000
    expect(p.feeSoFar, r(2500)); // half collected
    expect(s.balance, r(22500));
    final fixed = partnerStatement(
      sample(fee: PartnerFee.fixed(r(8000))),
      'Antcep',
    );
    expect(fixed.projects.single.feeSoFar, r(4000));
  });

  test('money from Antcep tagged in your ledger, with their 10% TDS', () {
    final book = sample();
    book.txns.add(
      withBizTag(
        Txn(
          id: 'in',
          date: d(10, 20),
          type: TxnType.income,
          amount: r(18000),
          accountId: 'hdfc',
          description: 'Antcep transfer',
        ),
        const BizTag(
          kind: BizTagKind.release,
          company: 'Antcep',
          projectId: 'p1',
          tdsPct: 0.1,
        ),
      ),
    );
    final s = partnerStatement(book, 'Antcep');
    expect(s.released, r(18000));
    expect(s.releasedTds, r(2000)); // 20,000 gross
    expect(s.balance, r(5000));
    expect(book.txns.single.type, TxnType.income);
    // Codec keeps the company.
    final back = txnFromJson(txnToJson(book.txns.single)).business!;
    expect(back.kind, BizTagKind.release);
    expect(back.company, 'Antcep');
  });

  test('cash split: profit, fee, TDS and GST credit on the way', () {
    final book = sample(fee: const PartnerFee.percent(0.05));
    final eb = effectiveBusiness(book);
    final f = BusinessFigures.of(eb).projects['p1']!;
    final c = cashSplit(eb, f);
    expect(c.profit, f.netMargin);
    expect(c.fee, r(5000));
    expect(c.clientTds, r(10000)); // 10% of 1,00,000
    expect(c.gstHeld, r(7200)); // 18% of 40,000
    expect(c.inHand + c.later + c.fee, c.profit);
    // Partner terms and fees survive saving.
    final j = businessToJson(book.business)!;
    final copy = businessFromJson(j);
    expect(copy.project('p1')!.fee.pct, 0.05);
    expect(copy.partnerFor('ANTCEP')!.payoutTdsPct, 0.10);
  });

  test('money in that names Antcep is suggested as money from Antcep', () {
    final book = sample();
    book.txns.add(
      Txn(
        id: 'in',
        date: d(10, 20),
        type: TxnType.income,
        amount: r(18000),
        accountId: 'hdfc',
        description: 'NEFT ANTCEP DESIGNS',
      ),
    );
    final x = untaggedBusiness(book).single;
    expect(x.guess.kind, BizTagKind.release);
    expect(x.guess.company, 'Antcep');
    expect(x.guess.tdsPct, 0.1);
  });
}

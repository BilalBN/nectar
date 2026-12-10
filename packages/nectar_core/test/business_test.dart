import 'dart:convert';

import 'package:nectar_core/nectar_core.dart';
import 'package:test/test.dart';

Paise r(num rupees) => rupeesToPaise(rupees);

/// A small tracker in the same shape as the Business Project Tracker sheet.
List<int> sampleSheet({num? savedSelling}) {
  final head = [
    'Project ID', 'Project Name', 'Company', 'Client', 'Status', //
    'Start Date', 'End Date', 'Client GST %', 'TDS %',
    'How Payment Flows (notes)', 'Vendor Cost', 'Selling Price',
  ];
  return encodeXlsx({
    'Lists': [
      ['Lists'],
      [],
      [],
      ['Company', 'Expense Category', 'Entity', 'GST Registered?'],
      ['Antcep', 'Travel', 'Antcep', 'Yes'],
      ['Gridnova', 'Software / Subscription', 'Gridnova', 'No'],
    ],
    'Accounts': [
      ['Accounts'],
      [],
      [],
      [
        'Account Nickname',
        'Account Holder',
        'Ownership',
        'Mainly Used For',
        'Bank / UPI',
        'Last 4 Digits',
        'Tracked Balance',
      ],
      [
        'Antcep - Current',
        'ANTCEP',
        'Company',
        'Antcep',
        'IndusInd',
        1199,
        32400,
      ],
      ['Bilal - HDFC', 'BILAL', 'Own', 'Personal', 'HDFC', 1996, -1000],
      [
        'Friend - Kotak',
        'FRIEND',
        'Third-party',
        'Gridnova',
        'Kotak',
        8018,
        10000,
      ],
    ],
    'Vendors': [
      ['Vendors'],
      [],
      [],
      ['Vendor Name', 'Type', 'Services', 'Default TDS %', 'TDS Section'],
      ['Studio', 'Company', 'Design', 0.1, '194J - Professional'],
    ],
    'Projects': [
      ['Projects'],
      [],
      [],
      head,
      [
        'P-1',
        'Museum UI',
        'Antcep',
        'CAX',
        'Confirmed',
        DateTime.utc(2026, 9, 1),
        null,
        0.18,
        0.1,
        'Client pays Antcep',
      ],
      [
        'P-2',
        'Game',
        'Gridnova',
        'CAX',
        'In Progress',
        DateTime.utc(2026, 10, 1),
        null,
        0,
        0,
        'Client pays friend',
      ],
      [
        'TOTAL',
        null,
        null,
        null,
        null,
        null,
        null,
        null,
        null,
        null,
        null,
        savedSelling,
      ],
    ],
    'Costs': [
      ['Costs'],
      [],
      [],
      [
        'Project ID',
        'Line Item',
        'Vendor',
        'Work Done by This Vendor',
        'Quote Ref',
        'Line Status',
        'Vendor Cost (ex-GST)',
        'Vendor GST %',
        'Markup %',
        'Selling Price (override)',
      ],
      ['P-1', 'Wall', 'Studio', 'UI', 'Q-1', 'Approved', 100000, 0.18, 0.4],
      ['P-1', 'Poster', 'Studio', 'UI', 'Q-1', 'Quoted', 50000, 0.18, 0.5],
      [
        'P-2',
        'Build',
        'Coder',
        'Dev',
        'Q-2',
        'Approved',
        10000,
        0.18,
        0,
        15000,
      ],
    ],
    'Vendor Payments': [
      ['Vendor Payments'],
      [],
      [],
      [
        'Project ID',
        'Date',
        'Vendor',
        'Line Item',
        'Milestone / Ref',
        '% of Line',
        'Base Override',
        'TDS %',
        'Paid From Account',
      ],
      [
        'P-1',
        DateTime.utc(2026, 10, 5),
        'Studio',
        'Wall',
        'Advance',
        0.2,
        null,
        0.1,
        'Antcep - Current',
      ],
    ],
    'Receipts': [
      ['Receipts'],
      [],
      [],
      [
        'Project ID',
        'Date',
        'Description / Milestone',
        'Invoice # (optional)',
        'Amount Received',
        'Received Into Account',
        'Payment Mode',
        'Notes',
        'Invoice Base (ex-GST)',
        'TDS %',
      ],
      [
        'P-1',
        DateTime.utc(2026, 10, 1),
        'Advance',
        'INV-1',
        54000,
        'Antcep - Current',
        'Bank Transfer',
        null,
        50000,
        0.1,
      ],
      [
        'P-2',
        DateTime.utc(2026, 10, 2),
        'Advance',
        'NA',
        10000,
        'Friend - Kotak',
        'UPI',
        null,
        10000,
        0,
      ],
    ],
    'Transfers': [
      ['Transfers'],
      [],
      [],
      [
        'Date',
        'From Account',
        'To Account',
        'Amount',
        'Project ID (optional)',
        'Notes',
      ],
    ],
    'Expenses': [
      ['Expenses'],
      [],
      [],
      [
        'Project ID',
        'Date',
        'Expense Item',
        'Category',
        'Amount (₹)',
        'Billable to Client?',
        'Paid From Account',
        'Paid By',
        'Reimbursed?',
      ],
      [
        'P-1',
        DateTime.utc(2026, 10, 3),
        'Taxi',
        'Travel',
        1000,
        'No',
        'Bilal - HDFC',
        'Bilal',
        'No',
      ],
    ],
  });
}

void main() {
  group('business figures follow the sheet', () {
    final imp = BusinessSheetImport.fromXlsx(sampleSheet());
    final b = imp.book;
    final f = BusinessFigures.of(b);
    final p1 = f.projects['proj-p-1']!;
    final p2 = f.projects['proj-p-2']!;

    test('reads every tab', () {
      expect(b.projects, hasLength(2));
      expect(b.lines, hasLength(3));
      expect(b.vendors.map((v) => v.name), ['Studio', 'Coder']);
      expect(imp.notes.single, contains('Added vendor "Coder"'));
      expect(b.gstRegistered, {'Antcep'});
      expect(b.accounts[2].isThirdParty, isTrue);
      expect(b.accounts[0].last4, '1199');
    });

    test('project money', () {
      expect(p1.cost, r(100000));
      expect(p1.selling, r(140000));
      expect(p1.margin, r(40000));
      expect(p1.expected, r(151200)); // 140000 + 18% GST - 10% TDS
      expect(p1.received, r(54000));
      expect(p1.clientBalance, r(97200));
      expect(p1.payable, r(118000));
      expect(p1.paidVendors, r(23600));
      expect(p1.vendorBalance, r(94400));
      expect(p1.pendingScope, r(75000));
      expect(p1.expenses, r(1000));
      expect(p1.netMargin, r(39000));
      expect(p1.gstCollected, r(9000));
      expect(p1.tdsByClient, r(5000));
      expect(p1.vendorTds, r(2000));
      expect(p1.vendorGst, r(3600));
      expect(p1.vendorNet, r(21600));
      expect(p1.cashProfit, r(31400));
      expect(p1.payStatus, ClientPayStatus.partlyPaid);
    });

    test('GST on an unregistered company is a real cost', () {
      expect(p2.selling, r(15000));
      expect(p2.unrecoverableGst, r(1800));
      expect(p2.netMargin, r(3200));
      expect(f.netGst(imp.companies), r(5400));
      expect(f.unrecoverableGst(imp.companies), r(1800));
    });

    test('accounts, vendors, tax', () {
      expect(f.accounts['bacc-antcep-current']!.tracked, r(32400));
      expect(f.accounts['bacc-bilal-hdfc']!.tracked, r(-1000));
      expect(f.heldByThirdParties, r(10000));
      expect(f.vendors['vendor-studio']!.paid, r(23600));
      expect(f.vendors['vendor-studio']!.balance, r(94400));
      expect(f.tdsClaimable, r(5000));
      expect(f.activeProjects, 2);
      final line = f.lines[b.lines.first.id]!;
      expect(line.vendorStatus, 'Partial');
      expect(f.expensesByCategory.first.ownCost, r(1000));
    });

    test('stages and what you keep after tax', () {
      expect(f.stageOf('proj-p-1'), ProjectStage.invoiced); // money came in
      final due = f.vendorTdsDue.single;
      expect(due.amount, r(2000));
      expect(due.dueBy, DateTime.utc(2026, 11, 7));
      // cash 41,400 - vendor TDS 2,000 - net GST 5,400 + client TDS 5,000
      expect(f.keepAfterTax(imp.companies), r(39000));
    });

    test('at the end: profit, TDS still to come, deposited TDS', () {
      for (final p in f.projects.values) {
        expect(p.inBankAtEnd, p.netMargin - p.clientTdsAtEnd);
        expect(p.clientTdsToCome, p.clientTdsAtEnd - p.tdsByClient);
        expect(p.ownExpenses, p.expenses - p.billableExpenses);
      }
      expect(f.inBankAtEnd + f.clientTdsAtEnd, f.netMargin);
      expect(f.vendorTdsOpen, hasLength(1));
      expect(f.vendorTdsDue.single.payments, isNotEmpty);
      final key = f.vendorTdsDue.single.key;
      expect(key, '2026-10');
      final j = businessToJson(b)!;
      j['meta'] = {
        ...bizMetaToJson(b),
        'tdsDeposited': [key],
      };
      final copy = businessFromJson(j);
      final g = BusinessFigures.of(copy);
      expect(g.vendorTdsOpen, isEmpty);
      expect(g.vendorTdsUndeposited, 0);
    });

    test('checks saved sheet figures against its own', () {
      final checks = imp.check();
      expect(checks.where((c) => !c.matches), isEmpty);
      expect(
        checks.map((c) => c.label),
        contains('Antcep - Current tracked balance'),
      );
      final wrong = BusinessSheetImport.fromXlsx(sampleSheet(savedSelling: 1))
          .check();
      expect(
        wrong.where((c) => !c.matches).single.label,
        'Total selling price',
      );
    });
  });

  test('business records survive saving and loading', () {
    final imp = BusinessSheetImport.fromXlsx(sampleSheet());
    final book = NectarBook(startDate: DateTime.utc(2026, 4, 1))
      ..business = imp.book;
    final again = bookFromJson(
      jsonDecode(jsonEncode(bookToJson(book))) as Map<String, Object?>,
    );
    expect(jsonEncode(bookToJson(again)), jsonEncode(bookToJson(book)));
    final f = BusinessFigures.of(again.business);
    expect(f.cashProfit, r(31400 + 10000));
    // A book without business stays as it was.
    final plain = bookToJson(NectarBook(startDate: DateTime.utc(2026, 4, 1)));
    expect(plain.containsKey('business'), isFalse);
  });

  test('business changes sync between devices', () {
    var t = 1000;
    final mac = SyncedBook(
      NectarBook(startDate: DateTime.utc(2026, 4, 1)),
      SyncState(deviceId: 'mac'),
      now: () => t++,
    );
    final phone = SyncedBook(
      NectarBook(startDate: DateTime.utc(2026, 4, 1)),
      SyncState(deviceId: 'phone'),
      now: () => t++,
    );
    mac.book.business = BusinessSheetImport.fromXlsx(sampleSheet()).book;
    mac.recordEverything();
    phone.applyRemote(mac.sync.outbox);
    expect(phone.book.business.projects, hasLength(2));
    expect(phone.book.business.gstRegistered, {'Antcep'});
    expect(
      BusinessFigures.of(phone.book.business).clientsOwe,
      BusinessFigures.of(mac.book.business).clientsOwe,
    );

    mac.sync.outbox.clear();
    final p = phone.book.business.projects.first;
    phone.putBiz(p.copyWith(status: ProjectStatus.completed));
    phone.deleteBiz(phone.book.business.expenses.single);
    mac.applyRemote(phone.sync.outbox);
    expect(mac.book.business.projects.first.status, ProjectStatus.completed);
    expect(mac.book.business.expenses, isEmpty);

    // A fresh import replaces everything, on both devices.
    phone.sync.outbox.clear();
    final smaller = BusinessSheetImport.fromXlsx(sampleSheet()).book;
    smaller.projects.removeLast();
    mac.replaceBusiness(smaller);
    phone.applyRemote(mac.sync.outbox);
    expect(phone.book.business.projects, hasLength(1));
    expect(phone.book.business.expenses, hasLength(1));
  });

  group('links with the personal ledger', () {
    NectarBook setUp0() {
      final book = NectarBook(
        startDate: DateTime.utc(2026, 9, 1),
        accounts: [
          Account(id: 'acc-hdfc', name: 'HDFC Bank', kind: AccountKind.bank),
          Account(
            id: 'acc-card',
            name: 'HDFC Rupay',
            kind: AccountKind.creditCard,
          ),
        ],
      );
      book.business = BusinessSheetImport.fromXlsx(sampleSheet()).book;
      return book;
    }

    test('suggests which business account is which ledger account', () {
      final book = setUp0();
      final links = suggestAccountLinks(book);
      expect(links, {'bacc-bilal-hdfc': 'acc-hdfc'});
    });

    test('matches, near-misses, gaps and lone ledger entries', () {
      final book = setUp0();
      final b = book.business;
      b.accounts[1] = b.accounts[1].copyWith(ledgerAccountId: 'acc-hdfc');
      // Pay the vendor from HDFC too, and once more later.
      b.payments.add(
        VendorPayment(
          id: 'vp2',
          projectId: 'proj-p-1',
          date: DateTime.utc(2026, 10, 20),
          vendorId: 'vendor-studio',
          lineId: b.lines.first.id,
          base: r(10000),
          accountId: 'bacc-bilal-hdfc',
        ),
      );
      b.payments.add(
        VendorPayment(
          id: 'vp3',
          projectId: 'proj-p-1',
          date: DateTime.utc(2026, 11, 20),
          vendorId: 'vendor-studio',
          base: r(5000),
          accountId: 'bacc-bilal-hdfc',
        ),
      );
      Txn t(String id, int day, int month, num amount, String what) => Txn(
        id: id,
        date: DateTime.utc(2026, month, day),
        type: TxnType.expense,
        amount: r(amount),
        accountId: 'acc-hdfc',
        description: what,
        category: 'Client or Vendor Payment',
      );
      book.txns.addAll([
        t('taxi', 4, 10, 1000, 'Taxi to site'),
        t('studio', 21, 10, 8000, 'Studio advance'),
        t('other', 1, 12, 2500, 'Studio extra'),
      ]);
      final s = suggestLinks(book);
      LinkSuggestion of(LinkKind k) => s.firstWhere((x) => x.kind == k);
      expect(of(LinkKind.match).txn!.id, 'taxi');
      expect(of(LinkKind.amountDiffers).txn!.id, 'studio');
      expect(of(LinkKind.amountDiffers).difference, r(-2000));
      final missing = of(LinkKind.missing);
      expect(missing.proposed!.amount, r(5000));
      expect(missing.proposed!.entity, 'Antcep');
      expect(missing.proposed!.claim, Claim.toClaim);
      expect(of(LinkKind.onlyInLedger).txn!.id, 'other');

      // Approving the match links it; it then shows as linked.
      final m = of(LinkKind.match).movement!;
      final linked = m.linkedTo(['taxi']) as ProjectExpense;
      b.expenses[0] = linked;
      expect(
        suggestLinks(book).where((x) => x.kind == LinkKind.linked),
        hasLength(1),
      );
      // A later change to the ledger amount shows as drifted.
      book.txns[0] = book.txns[0].copyWith(amount: r(900));
      expect(
        suggestLinks(book).where((x) => x.kind == LinkKind.drifted),
        hasLength(1),
      );
      // Dismissed suggestions stay away.
      b.ignoredLinks.add('txn:other');
      expect(
        suggestLinks(book).where((x) => x.kind == LinkKind.onlyInLedger),
        isEmpty,
      );
    });
  });

  group('business quick entry', () {
    final b = BusinessSheetImport.fromXlsx(sampleSheet()).book;
    final today = DateTime.utc(2026, 12, 7);

    test('a vendor payment', () {
      final d = parseBizEntry(
        'Paid Studio 10k for P-1 from HDFC',
        b,
        date: today,
      );
      expect(d.kind, MovementKind.vendorPayment);
      expect(d.amount, r(10000));
      expect(d.vendorId, 'vendor-studio');
      expect(d.projectId, 'proj-p-1');
      expect(d.lineId, b.lines.first.id); // the only approved Studio line
      expect(d.accountId, 'bacc-bilal-hdfc');
      expect(d.missing, isEmpty);
    });

    test('a client payment into a company account', () {
      final d = parseBizEntry(
        'Received 1.5L for museum into antcep',
        b,
        date: today,
      );
      expect(d.kind, MovementKind.receipt);
      expect(d.amount, r(150000));
      expect(d.projectId, 'proj-p-1');
      expect(d.accountId, 'bacc-antcep-current');
    });

    test('an expense and a transfer', () {
      final e = parseBizEntry(
        '1180 hosting for game from hdfc',
        b,
        date: today,
      );
      expect(e.kind, MovementKind.expense);
      expect(e.projectId, 'proj-p-2');
      expect(e.item, 'hosting');
      final t = parseBizEntry('moved 10000 from kotak to hdfc', b, date: today);
      expect(t.kind, MovementKind.transfer);
      expect(t.accountId, 'bacc-friend-kotak');
      expect(t.toAccountId, 'bacc-bilal-hdfc');
    });
  });
}

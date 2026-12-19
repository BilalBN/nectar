// The business side as you see it: business-only records (company and
// third-party accounts), plus every ledger entry tagged as business money.
// Your own accounts appear once, as the accounts in your ledger.
import '../book.dart';
import '../model.dart';
import 'model.dart';

const ledgerPrefix = 'ledger:';
const txnPrefix = 'txn:';

/// The business account id for a ledger account.
String ledgerBizId(String accountId) => '$ledgerPrefix$accountId';

/// The ledger account behind a business account id, if it is one.
String? ledgerIdOf(String bizAccountId) => bizAccountId.startsWith(ledgerPrefix)
    ? bizAccountId.substring(ledgerPrefix.length)
    : null;

/// The ledger entry behind a business record id, if it is one.
String? txnIdOf(String recordId) => recordId.startsWith(txnPrefix)
    ? recordId.substring(txnPrefix.length)
    : null;

const partnerPrefix = 'partner:';

/// The account a billing partner pays you from: theirs in the tracker
/// ("Antcep - Current"), or one standing for them.
String partnerAccountId(BusinessBook b, String company) {
  final n = normalizeName(company);
  final theirs = b.accounts.where(
    (a) =>
        a.ledgerAccountId == null &&
        a.ownership != Ownership.own &&
        (normalizeName(a.name).contains(n) ||
            normalizeName(a.holder ?? '').contains(n)),
  );
  return theirs.firstOrNull?.id ?? '$partnerPrefix$company';
}

BusinessBook effectiveBusiness(NectarBook book) {
  final b = book.business;
  // Business accounts that are really ledger accounts fold into them.
  final remap = <String, String>{
    for (final a in b.accounts)
      if (a.ledgerAccountId != null) a.id: ledgerBizId(a.ledgerAccountId!),
  };
  String acc(String id) => remap[id] ?? id;
  final used = <String>{};

  final payments = <VendorPayment>[
    for (final p in b.payments)
      VendorPayment(
        id: p.id,
        projectId: p.projectId,
        date: p.date,
        vendorId: p.vendorId,
        base: p.base,
        accountId: acc(p.accountId),
        lineId: p.lineId,
        milestone: p.milestone,
        gstPct: p.gstPct,
        tdsPct: p.tdsPct,
        vendorInvoiceNo: p.vendorInvoiceNo,
        notes: p.notes,
        ledgerTxnIds: p.ledgerTxnIds,
      ),
  ];
  final receipts = <ClientReceipt>[
    for (final r in b.receipts)
      ClientReceipt(
        id: r.id,
        projectId: r.projectId,
        date: r.date,
        amount: r.amount,
        accountId: acc(r.accountId),
        description: r.description,
        invoiceNo: r.invoiceNo,
        mode: r.mode,
        notes: r.notes,
        invoiceBase: r.invoiceBase,
        gstPct: r.gstPct,
        tdsPct: r.tdsPct,
        ledgerTxnIds: r.ledgerTxnIds,
      ),
  ];
  final expenses = <ProjectExpense>[
    for (final e in b.expenses)
      ProjectExpense(
        id: e.id,
        projectId: e.projectId,
        date: e.date,
        item: e.item,
        category: e.category,
        amount: e.amount,
        billable: e.billable,
        accountId: acc(e.accountId),
        paidBy: e.paidBy,
        reimbursed: e.reimbursed,
        notes: e.notes,
        ledgerTxnIds: e.ledgerTxnIds,
      ),
  ];
  final transfers = <BizTransfer>[
    for (final t in b.transfers)
      BizTransfer(
        id: t.id,
        date: t.date,
        fromId: acc(t.fromId),
        toId: acc(t.toId),
        amount: t.amount,
        projectId: t.projectId,
        notes: t.notes,
        ledgerTxnIds: t.ledgerTxnIds,
      ),
  ];
  for (final r in [...payments, ...receipts, ...expenses]) {
    used.add(switch (r) {
      VendorPayment() => r.accountId,
      ClientReceipt() => r.accountId,
      ProjectExpense() => r.accountId,
      _ => '',
    });
  }
  for (final t in transfers) {
    used
      ..add(t.fromId)
      ..add(t.toId);
  }

  // Tagged ledger entries.
  for (final t in book.txns) {
    final tag = t.business;
    if (tag == null) continue;
    final a = ledgerBizId(t.accountId);
    used.add(a);
    switch (tag.kind) {
      case BizTagKind.vendorPayment:
        if (tag.vendorId == null) continue;
        payments.add(
          VendorPayment(
            id: '$txnPrefix${t.id}',
            projectId: tag.projectId,
            date: t.date,
            vendorId: tag.vendorId!,
            lineId: tag.lineId,
            milestone: tag.milestone ?? t.description,
            base: baseFromNet(t.amount, tag.gstPct, tag.tdsPct),
            gstPct: tag.gstPct,
            tdsPct: tag.tdsPct,
            accountId: a,
            vendorInvoiceNo: tag.docNo,
            notes: t.notes,
          ),
        );
      case BizTagKind.receipt:
        if (tag.projectId == null) continue;
        receipts.add(
          ClientReceipt(
            id: '$txnPrefix${t.id}',
            projectId: tag.projectId!,
            date: t.date,
            amount: t.amount,
            accountId: a,
            description: tag.milestone ?? t.description,
            invoiceNo: tag.docNo,
            notes: t.notes,
            invoiceBase:
                tag.invoiceBase ??
                (t.amount / (1 + tag.gstPct - tag.tdsPct)).round(),
            gstPct: tag.gstPct,
            tdsPct: tag.tdsPct,
          ),
        );
      case BizTagKind.release:
        final company = tag.company;
        if (company == null) continue;
        final from = partnerAccountId(b, company);
        used.add(from);
        transfers.add(
          BizTransfer(
            id: '$txnPrefix${t.id}',
            date: t.date,
            fromId: from,
            toId: a,
            amount: t.amount,
            projectId: tag.projectId,
            notes: tag.milestone ?? t.description,
          ),
        );
      case BizTagKind.transfer:
        final String from, to;
        if (t.type == TxnType.transfer) {
          if (t.toAccountId == null) continue;
          from = a;
          to = ledgerBizId(t.toAccountId!);
        } else {
          if (tag.account == null) continue;
          final other = acc(tag.account!);
          final inward = t.type.isInflow;
          from = inward ? other : a;
          to = inward ? a : other;
        }
        used
          ..add(from)
          ..add(to);
        transfers.add(
          BizTransfer(
            id: '$txnPrefix${t.id}',
            date: t.date,
            fromId: from,
            toId: to,
            amount: t.amount,
            projectId: tag.projectId,
            notes: tag.milestone,
          ),
        );
      case BizTagKind.expense:
        if (tag.projectId == null) continue;
        expenses.add(
          ProjectExpense(
            id: '$txnPrefix${t.id}',
            projectId: tag.projectId!,
            date: t.date,
            item: t.description,
            category: tag.expenseCategory,
            amount: t.amount,
            billable: tag.billable,
            accountId: a,
            notes: t.notes,
          ),
        );
    }
  }

  // Accounts: business-only ones, then your ledger accounts (all of them
  // that are open, and any closed one that business money went through).
  final accounts = <BizAccount>[
    for (final a in b.accounts)
      if (a.ledgerAccountId == null) a,
    // A partner that paid you with no account of theirs in the tracker.
    for (final id in used)
      if (id.startsWith(partnerPrefix) && !b.accounts.any((a) => a.id == id))
        BizAccount(
          id: id,
          name: id.substring(partnerPrefix.length),
          ownership: Ownership.company,
        ),
    for (final a in book.accounts)
      if (!a.archived || used.contains(ledgerBizId(a.id)))
        BizAccount(
          id: ledgerBizId(a.id),
          name: a.name,
          ownership: Ownership.own,
          last4: a.last4,
          ledgerAccountId: a.id,
          usedFor: a.isCard ? 'Card' : null,
        ),
  ];

  return BusinessBook(
    projects: b.projects,
    vendors: b.vendors,
    lines: b.lines,
    accounts: accounts,
    receipts: receipts,
    payments: payments,
    transfers: transfers,
    expenses: expenses,
    documents: b.documents,
    gstRegistered: b.gstRegistered,
    expenseCategories: b.expenseCategories,
    ignoredLinks: b.ignoredLinks,
    tdsDeposited: b.tdsDeposited,
    partners: b.partners,
  );
}

// The Business Project Tracker's typed tabs. Nectar writes only the
// columns you type into; the tracker's formula columns keep working.
//
// Money through your own accounts lives in your ledger with a business tag,
// and shows here like any other row. Accounts keep the tracker's names
// ("Bilal - HDFC Savings") even when Nectar knows them as ledger accounts.
import '../book.dart';
import '../ids.dart';
import '../model.dart';
import '../money.dart';
import '../business/effective.dart';
import '../business/model.dart';
import '../business/tagging.dart';
import 'plan.dart';
import 'values.dart';

/// What the tracker tabs share: names for ids and back.
class TrackerContext {
  TrackerContext(this.book) : eb = effectiveBusiness(book);
  final NectarBook book;

  /// The business side as Nectar sees it (tagged ledger entries included).
  final BusinessBook eb;

  BusinessBook get raw => book.business;

  String? accountName(String? id) {
    if (id == null || id.isEmpty) return null;
    final ledger = ledgerIdOf(id);
    if (ledger != null) {
      final linked = raw.accounts
          .where((a) => a.ledgerAccountId == ledger)
          .firstOrNull;
      if (linked != null) return linked.name;
      return book.accounts.where((a) => a.id == ledger).firstOrNull?.name ??
          ledger;
    }
    return raw.accounts.where((a) => a.id == id).firstOrNull?.name ??
        eb.accounts.where((a) => a.id == id).firstOrNull?.name;
  }

  /// The id Nectar uses for an account named in the tracker.
  String? accountId(String? name) {
    if (name == null) return null;
    final n = normalizeName(name);
    final b = raw.accounts.where((a) => normalizeName(a.name) == n).firstOrNull;
    if (b != null) {
      return b.ledgerAccountId == null ? b.id : ledgerBizId(b.ledgerAccountId!);
    }
    final l = book.accounts.where((a) => a.answersTo(name)).firstOrNull;
    return l == null ? null : ledgerBizId(l.id);
  }

  String? code(String? projectId) => eb.project(projectId)?.code;

  String? projectId(String? code) {
    if (code == null) return null;
    final n = normalizeName(code);
    return eb.projects.where((p) => normalizeName(p.code) == n).firstOrNull?.id;
  }

  String? vendorName(String? id) => eb.vendor(id ?? '')?.name;

  String? vendorId(String? name) {
    if (name == null) return null;
    final n = normalizeName(name);
    return eb.vendors.where((v) => normalizeName(v.name) == n).firstOrNull?.id;
  }

  CostLine? line(String? pid, String? vid, String? item) {
    if (pid == null || vid == null || item == null) return null;
    final n = normalizeName(item);
    return eb.lines
        .where(
          (l) =>
              l.projectId == pid &&
              l.vendorId == vid &&
              normalizeName(l.item) == n,
        )
        .firstOrNull;
  }

  /// All the tracker's tabs, in the order they should sync (things other
  /// rows refer to first).
  List<TabAdapter> adapters() => [
    AccountsAdapter(this),
    VendorsAdapter(this),
    ProjectsAdapter(this),
    CostsAdapter(this),
    ReceiptsAdapter(this),
    PaymentsAdapter(this),
    ExpensesAdapter(this),
    TransfersAdapter(this),
  ];
}

String? _none(String? s) {
  if (s == null) return null;
  final t = s.trim();
  return (t.isEmpty || t == 'None' || t == 'NA' || t == '-') ? null : t;
}

double _pct(Object? v) => (cellNum(v) ?? 0).toDouble();
num? _rupees(Paise? p) => p == null ? null : p / 100;
String _yes(bool b) => b ? 'Yes' : 'No';

abstract class _TrackerTab extends TabAdapter {
  _TrackerTab(this.x);
  final TrackerContext x;
}

// ------------------------------------------------------------- accounts

class AccountsAdapter extends _TrackerTab {
  AccountsAdapter(super.x);
  @override
  String get tab => 'Accounts';
  @override
  List<String> get inputs => const [
    'Account Nickname',
    'Account Holder',
    'Ownership',
    'Mainly Used For',
    'Bank / UPI',
    'Last 4 Digits',
  ];

  @override
  Map<String, Object> records() {
    final out = <String, Object>{for (final a in x.raw.accounts) a.id: a};
    // Your ledger accounts that carry business money but have no tracker
    // account yet get one.
    final used = <String>{
      for (final p in x.eb.payments) p.accountId,
      for (final r in x.eb.receipts) r.accountId,
      for (final e in x.eb.expenses) e.accountId,
      for (final t in x.eb.transfers) ...[t.fromId, t.toId],
    };
    for (final id in used) {
      final ledger = ledgerIdOf(id);
      if (ledger == null) continue;
      if (x.raw.accounts.any((a) => a.ledgerAccountId == ledger)) continue;
      final acc = x.book.accounts.where((a) => a.id == ledger).firstOrNull;
      if (acc == null) continue;
      out[id] = BizAccount(
        id: id,
        name: acc.name,
        ownership: Ownership.own,
        ledgerAccountId: ledger,
      );
    }
    return out;
  }

  @override
  Cells toCells(Object record) {
    final a = record as BizAccount;
    return {
      'Account Nickname': a.name,
      'Account Holder': a.holder,
      'Ownership': switch (a.ownership) {
        Ownership.own => 'Own',
        Ownership.company => 'Company',
        Ownership.thirdParty => 'Third-party',
      },
      'Mainly Used For': a.usedFor,
      'Bank / UPI': a.bank,
      'Last 4 Digits': a.last4,
    };
  }

  @override
  Parsed parse(Cells c, {String? id}) {
    final name = cellText(c['Account Nickname']);
    if (name == null) return Parsed.bad(['No account name']);
    final old = x.raw.accounts.where((a) => a.id == id).firstOrNull;
    final l4 = cellNum(c['Last 4 Digits']);
    return Parsed(
      BizAccount(
        id: id ?? slugId('bacc', name),
        name: name,
        holder: cellText(c['Account Holder']),
        ownership: switch (normalizeName(cellText(c['Ownership']) ?? '')) {
          'company' => Ownership.company,
          'third-party' || 'third party' => Ownership.thirdParty,
          _ => Ownership.own,
        },
        usedFor: cellText(c['Mainly Used For']),
        bank: cellText(c['Bank / UPI']),
        last4: l4 == null
            ? cellText(c['Last 4 Digits'])
            : l4.toInt().toString().padLeft(4, '0'),
        ledgerAccountId: old?.ledgerAccountId,
      ),
    );
  }

  @override
  bool skip(Cells c) =>
      normalizeName(cellText(c['Account Nickname']) ?? '') == 'total';

  @override
  String? matchKey(Cells c) =>
      normalizeName(cellText(c['Account Nickname']) ?? '');

  @override
  String describe(Cells c) => cellText(c['Account Nickname']) ?? 'Account';
}

// -------------------------------------------------------------- vendors

class VendorsAdapter extends _TrackerTab {
  VendorsAdapter(super.x);
  @override
  String get tab => 'Vendors';
  @override
  List<String> get inputs => const [
    'Vendor Name',
    'Type',
    'Services',
    'Phone / Email',
    'Payment Details (UPI / bank ref)',
    'Notes',
    'Default TDS %',
    'TDS Section',
  ];

  @override
  Map<String, Object> records() => {for (final v in x.eb.vendors) v.id: v};

  @override
  Cells toCells(Object record) {
    final v = record as Vendor;
    return {
      'Vendor Name': v.name,
      'Type': v.type,
      'Services': v.services,
      'Phone / Email': v.contact,
      'Payment Details (UPI / bank ref)': v.paymentDetails,
      'Notes': v.notes,
      'Default TDS %': v.defaultTdsPct,
      'TDS Section': v.tdsSection,
    };
  }

  @override
  Parsed parse(Cells c, {String? id}) {
    final name = cellText(c['Vendor Name']);
    if (name == null) return Parsed.bad(['No vendor name']);
    return Parsed(
      Vendor(
        id: id ?? slugId('vendor', name),
        name: name,
        type: cellText(c['Type']),
        services: cellText(c['Services']),
        contact: cellText(c['Phone / Email']),
        paymentDetails: cellText(c['Payment Details (UPI / bank ref)']),
        notes: cellText(c['Notes']),
        defaultTdsPct: _pct(c['Default TDS %']),
        tdsSection: _none(cellText(c['TDS Section'])),
      ),
    );
  }

  @override
  bool skip(Cells c) =>
      normalizeName(cellText(c['Vendor Name']) ?? '') == 'total';

  @override
  String? matchKey(Cells c) => normalizeName(cellText(c['Vendor Name']) ?? '');

  @override
  String describe(Cells c) => cellText(c['Vendor Name']) ?? 'Vendor';
}

// ------------------------------------------------------------- projects

class ProjectsAdapter extends _TrackerTab {
  ProjectsAdapter(super.x);
  @override
  String get tab => 'Projects';
  @override
  List<String> get inputs => const [
    'Project ID',
    'Project Name',
    'Company',
    'Client',
    'Status',
    'Start Date',
    'End Date',
    'Client GST %',
    'TDS %',
    'How Payment Flows (notes)',
  ];
  @override
  Set<String> get dateHeaders => const {'Start Date', 'End Date'};

  @override
  Map<String, Object> records() => {for (final p in x.eb.projects) p.id: p};

  @override
  Cells toCells(Object record) {
    final p = record as Project;
    return {
      'Project ID': p.code,
      'Project Name': p.name,
      'Company': p.company,
      'Client': p.client,
      'Status': p.status.label,
      'Start Date': p.start,
      'End Date': p.end,
      'Client GST %': p.clientGstPct,
      'TDS %': p.tdsPct,
      'How Payment Flows (notes)': p.paymentFlow,
    };
  }

  @override
  Parsed parse(Cells c, {String? id}) {
    final code = cellText(c['Project ID']);
    if (code == null) return Parsed.bad(['No project ID']);
    final status = cellText(c['Status']);
    final parsed = ProjectStatus.parse(status);
    if (status != null && parsed == null) {
      return Parsed.bad(['Unknown status "$status"']);
    }
    return Parsed(
      Project(
        id: id ?? slugId('proj', code),
        code: code,
        name: cellText(c['Project Name']) ?? code,
        company: cellText(c['Company']),
        client: cellText(c['Client']),
        status: parsed ?? ProjectStatus.lead,
        start: cellDate(c['Start Date']),
        end: cellDate(c['End Date']),
        clientGstPct: _pct(c['Client GST %']),
        tdsPct: _pct(c['TDS %']),
        paymentFlow: cellText(c['How Payment Flows (notes)']),
        // The tracker has no column for the partner's fee: keep Nectar's.
        fee: x.eb.project(id)?.fee ?? const PartnerFee.none(),
      ),
    );
  }

  @override
  bool skip(Cells c) =>
      normalizeName(cellText(c['Project ID']) ?? '') == 'total';

  @override
  String? matchKey(Cells c) => normalizeName(cellText(c['Project ID']) ?? '');

  @override
  String describe(Cells c) => [
    cellText(c['Project ID']),
    cellText(c['Project Name']),
  ].whereType<String>().join(' · ');
}

// ---------------------------------------------------------------- costs

class CostsAdapter extends _TrackerTab {
  CostsAdapter(super.x);
  @override
  String get tab => 'Costs';
  @override
  List<String> get inputs => const [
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
    'Notes',
  ];

  @override
  Map<String, Object> records() => {for (final l in x.eb.lines) l.id: l};

  @override
  Cells toCells(Object record) {
    final l = record as CostLine;
    return {
      'Project ID': x.code(l.projectId),
      'Line Item': l.item,
      'Vendor': x.vendorName(l.vendorId),
      'Work Done by This Vendor': l.work,
      'Quote Ref': l.quoteRef,
      'Line Status': l.status.label,
      'Vendor Cost (ex-GST)': _rupees(l.cost),
      'Vendor GST %': l.vendorGstPct,
      'Markup %': l.markupPct,
      'Selling Price (override)': _rupees(l.sellingOverride),
      'Notes': l.notes,
    };
  }

  @override
  Parsed parse(Cells c, {String? id}) {
    final code = cellText(c['Project ID']);
    final item = cellText(c['Line Item']);
    final vendor = cellText(c['Vendor']);
    final issues = <String>[
      if (code == null) 'No project ID',
      if (item == null) 'No line item',
      if (vendor == null) 'No vendor',
    ];
    final pid = x.projectId(code);
    final vid = x.vendorId(vendor);
    if (code != null && pid == null) issues.add('Unknown project "$code"');
    if (vendor != null && vid == null) {
      issues.add('Unknown vendor "$vendor" (add them in Vendors first)');
    }
    final status = cellText(c['Line Status']);
    final st = LineStatus.parse(status);
    if (status != null && st == null) issues.add('Unknown status "$status"');
    if (issues.isNotEmpty) return Parsed.bad(issues);
    final sell = cellNum(c['Selling Price (override)']);
    return Parsed(
      CostLine(
        id: id ?? newId(),
        projectId: pid!,
        item: item!,
        vendorId: vid!,
        work: cellText(c['Work Done by This Vendor']),
        quoteRef: cellText(c['Quote Ref']),
        status: st ?? LineStatus.quoted,
        cost: rupeesToPaise(cellNum(c['Vendor Cost (ex-GST)']) ?? 0),
        vendorGstPct: _pct(c['Vendor GST %']),
        markupPct: cellNum(c['Markup %'])?.toDouble(),
        sellingOverride: sell == null ? null : rupeesToPaise(sell),
        notes: cellText(c['Notes']),
      ),
    );
  }

  @override
  String? matchKey(Cells c) => [
    normalizeName(cellText(c['Project ID']) ?? ''),
    normalizeName(cellText(c['Vendor']) ?? ''),
    normalizeName(cellText(c['Line Item']) ?? ''),
  ].join('|');

  @override
  String describe(Cells c) => [
    cellText(c['Project ID']),
    cellText(c['Line Item']),
    cellText(c['Vendor']),
  ].whereType<String>().join(' · ');
}

// ------------------------------------------------------------- receipts

class ReceiptsAdapter extends _TrackerTab {
  ReceiptsAdapter(super.x);
  @override
  String get tab => 'Receipts';
  @override
  List<String> get inputs => const [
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
  ];
  @override
  Set<String> get dateHeaders => const {'Date'};

  @override
  Map<String, Object> records() => {for (final r in x.eb.receipts) r.id: r};

  @override
  Cells toCells(Object record) {
    final r = record as ClientReceipt;
    return {
      'Project ID': x.code(r.projectId),
      'Date': r.date,
      'Description / Milestone': r.description.isEmpty ? null : r.description,
      'Invoice # (optional)': r.invoiceNo,
      'Amount Received': r.amount / 100,
      'Received Into Account': x.accountName(r.accountId),
      'Payment Mode': r.mode,
      'Notes': r.notes,
      'Invoice Base (ex-GST)': _rupees(r.invoiceBase),
      'TDS %': r.tdsPct,
    };
  }

  @override
  Parsed parse(Cells c, {String? id}) {
    final code = cellText(c['Project ID']);
    final date = cellDate(c['Date']);
    final amount = cellNum(c['Amount Received']);
    final accName = cellText(c['Received Into Account']);
    final pid = x.projectId(code);
    final acc = x.accountId(accName);
    final issues = <String>[
      if (code == null)
        'No project ID'
      else if (pid == null)
        'Unknown project "$code"',
      if (date == null) 'No date',
      if (amount == null) 'No amount',
      if (accName == null)
        'No account'
      else if (acc == null)
        'Unknown account "$accName"',
    ];
    if (issues.isNotEmpty) return Parsed.bad(issues);
    final base = cellNum(c['Invoice Base (ex-GST)']);
    final project = x.eb.project(pid)!;
    return Parsed(
      ClientReceipt(
        id: id ?? newId(),
        projectId: pid!,
        date: date!,
        amount: rupeesToPaise(amount!),
        accountId: acc!,
        description: cellText(c['Description / Milestone']) ?? '',
        invoiceNo: _none(cellText(c['Invoice # (optional)'])),
        mode: cellText(c['Payment Mode']),
        notes: cellText(c['Notes']),
        invoiceBase: base == null ? null : rupeesToPaise(base),
        // The tracker works GST out from the project.
        gstPct: base == null ? 0 : project.clientGstPct,
        tdsPct: _pct(c['TDS %']),
      ),
    );
  }

  @override
  bool replaced(Cells c) {
    final p = parse(c);
    return p.ok && x.raw.ignoredLinks.contains(settledKey(p.record!));
  }

  @override
  String? matchKey(Cells c) {
    final d = c['Date'];
    if (d is! DateTime) return null;
    return [
      normalizeName(cellText(c['Project ID']) ?? ''),
      norm(d),
      norm(cellNum(c['Amount Received'])),
    ].join('|');
  }

  @override
  String describe(Cells c) {
    final d = c['Date'];
    final a = cellNum(c['Amount Received']);
    return [
      if (d is DateTime) norm(d),
      cellText(c['Project ID']) ?? '',
      cellText(c['Description / Milestone']) ?? '',
      if (a != null) formatInr(rupeesToPaise(a)),
    ].where((s) => s.isNotEmpty).join(' · ');
  }
}

// ------------------------------------------------------------- payments

class PaymentsAdapter extends _TrackerTab {
  PaymentsAdapter(super.x);
  @override
  String get tab => 'Vendor Payments';
  @override
  List<String> get inputs => const [
    'Project ID',
    'Date',
    'Vendor',
    'Line Item',
    'Milestone / Ref',
    '% of Line',
    'Base Override',
    'TDS %',
    'Paid From Account',
    'Vendor Invoice #',
    'Notes',
  ];
  @override
  Set<String> get dateHeaders => const {'Date'};

  @override
  Map<String, Object> records() => {for (final p in x.eb.payments) p.id: p};

  @override
  Cells toCells(Object record) {
    final p = record as VendorPayment;
    return {
      'Project ID': x.code(p.projectId),
      'Date': p.date,
      'Vendor': x.vendorName(p.vendorId),
      'Line Item': x.eb.line(p.lineId)?.item,
      'Milestone / Ref': p.milestone,
      '% of Line': null,
      'Base Override': p.base / 100,
      'TDS %': p.tdsPct,
      'Paid From Account': x.accountName(p.accountId),
      'Vendor Invoice #': p.vendorInvoiceNo,
      'Notes': p.notes,
    };
  }

  @override
  Parsed parse(Cells c, {String? id}) {
    final code = cellText(c['Project ID']);
    final date = cellDate(c['Date']);
    final vendor = cellText(c['Vendor']);
    final accName = cellText(c['Paid From Account']);
    final pid = x.projectId(code);
    final vid = x.vendorId(vendor);
    final acc = x.accountId(accName);
    final item = cellText(c['Line Item']);
    final line = x.line(pid, vid, item);
    final pct = cellNum(c['% of Line']);
    final override = cellNum(c['Base Override']);
    final issues = <String>[
      if (code != null && pid == null) 'Unknown project "$code"',
      if (date == null) 'No date',
      if (vendor == null)
        'No vendor'
      else if (vid == null)
        'Unknown vendor "$vendor"',
      if (accName == null)
        'No account'
      else if (acc == null)
        'Unknown account "$accName"',
      if (item != null && pid != null && vid != null && line == null)
        '"$item" isn\'t one of this vendor\'s lines on $code',
      if (override == null && (pct == null || line == null)) 'No amount',
    ];
    if (issues.isNotEmpty) return Parsed.bad(issues);
    final base = override != null
        ? rupeesToPaise(override)
        : roundRupee(line!.cost * pct!);
    final old = x.eb.payments.where((p) => p.id == id).firstOrNull;
    return Parsed(
      VendorPayment(
        id: id ?? newId(),
        projectId: pid,
        date: date!,
        vendorId: vid!,
        lineId: line?.id,
        milestone: cellText(c['Milestone / Ref']),
        base: base,
        gstPct: line == null || line.cost == 0
            ? (old?.gstPct ?? 0)
            : line.payable / line.cost - 1,
        tdsPct: _pct(c['TDS %']),
        accountId: acc!,
        vendorInvoiceNo: cellText(c['Vendor Invoice #']),
        notes: cellText(c['Notes']),
      ),
    );
  }

  @override
  bool replaced(Cells c) {
    final p = parse(c);
    return p.ok && x.raw.ignoredLinks.contains(settledKey(p.record!));
  }

  @override
  String? matchKey(Cells c) {
    final d = c['Date'];
    if (d is! DateTime) return null;
    return [
      normalizeName(cellText(c['Project ID']) ?? ''),
      normalizeName(cellText(c['Vendor']) ?? ''),
      norm(d),
    ].join('|');
  }

  @override
  String describe(Cells c) {
    final d = c['Date'];
    final a = cellNum(c['Base Override']);
    return [
      if (d is DateTime) norm(d),
      cellText(c['Vendor']) ?? '',
      cellText(c['Project ID']) ?? 'advance',
      if (a != null) formatInr(rupeesToPaise(a)),
    ].where((s) => s.isNotEmpty).join(' · ');
  }
}

// ------------------------------------------------------------- expenses

class ExpensesAdapter extends _TrackerTab {
  ExpensesAdapter(super.x);
  @override
  String get tab => 'Expenses';
  @override
  List<String> get inputs => const [
    'Project ID',
    'Date',
    'Expense Item',
    'Category',
    'Amount (₹)',
    'Billable to Client?',
    'Paid From Account',
    'Paid By',
    'Reimbursed?',
    'Notes',
  ];
  @override
  Set<String> get dateHeaders => const {'Date'};

  @override
  Map<String, Object> records() => {for (final e in x.eb.expenses) e.id: e};

  @override
  Cells toCells(Object record) {
    final e = record as ProjectExpense;
    return {
      'Project ID': x.code(e.projectId),
      'Date': e.date,
      'Expense Item': e.item,
      'Category': e.category,
      'Amount (₹)': e.amount / 100,
      'Billable to Client?': _yes(e.billable),
      'Paid From Account': x.accountName(e.accountId),
      'Paid By': e.paidBy,
      'Reimbursed?': _yes(e.reimbursed),
      'Notes': e.notes,
    };
  }

  @override
  Parsed parse(Cells c, {String? id}) {
    final code = cellText(c['Project ID']);
    final date = cellDate(c['Date']);
    final amount = cellNum(c['Amount (₹)']);
    final accName = cellText(c['Paid From Account']);
    final pid = x.projectId(code);
    final acc = x.accountId(accName);
    final issues = <String>[
      if (code == null)
        'No project ID'
      else if (pid == null)
        'Unknown project "$code"',
      if (date == null) 'No date',
      if (amount == null) 'No amount',
      if (accName == null)
        'No account'
      else if (acc == null)
        'Unknown account "$accName"',
    ];
    if (issues.isNotEmpty) return Parsed.bad(issues);
    return Parsed(
      ProjectExpense(
        id: id ?? newId(),
        projectId: pid!,
        date: date!,
        item: cellText(c['Expense Item']) ?? '',
        category: cellText(c['Category']),
        amount: rupeesToPaise(amount!),
        billable: cellText(c['Billable to Client?']) == 'Yes',
        accountId: acc!,
        paidBy: cellText(c['Paid By']),
        reimbursed: cellText(c['Reimbursed?']) == 'Yes',
        notes: cellText(c['Notes']),
      ),
    );
  }

  @override
  bool replaced(Cells c) {
    final p = parse(c);
    return p.ok && x.raw.ignoredLinks.contains(settledKey(p.record!));
  }

  @override
  String? matchKey(Cells c) {
    final d = c['Date'];
    if (d is! DateTime) return null;
    return [
      normalizeName(cellText(c['Project ID']) ?? ''),
      norm(d),
      norm(cellNum(c['Amount (₹)'])),
    ].join('|');
  }

  @override
  String describe(Cells c) {
    final d = c['Date'];
    final a = cellNum(c['Amount (₹)']);
    return [
      if (d is DateTime) norm(d),
      cellText(c['Project ID']) ?? '',
      cellText(c['Expense Item']) ?? '',
      if (a != null) formatInr(rupeesToPaise(a)),
    ].where((s) => s.isNotEmpty).join(' · ');
  }
}

// ------------------------------------------------------------ transfers

class TransfersAdapter extends _TrackerTab {
  TransfersAdapter(super.x);
  @override
  String get tab => 'Transfers';
  @override
  List<String> get inputs => const [
    'Date',
    'From Account',
    'To Account',
    'Amount',
    'Project ID (optional)',
    'Notes',
  ];
  @override
  Set<String> get dateHeaders => const {'Date'};

  @override
  Map<String, Object> records() => {for (final t in x.eb.transfers) t.id: t};

  @override
  Cells toCells(Object record) {
    final t = record as BizTransfer;
    return {
      'Date': t.date,
      'From Account': x.accountName(t.fromId),
      'To Account': x.accountName(t.toId),
      'Amount': t.amount / 100,
      'Project ID (optional)': x.code(t.projectId),
      'Notes': t.notes,
    };
  }

  @override
  Parsed parse(Cells c, {String? id}) {
    final date = cellDate(c['Date']);
    final amount = cellNum(c['Amount']);
    final from = cellText(c['From Account']);
    final to = cellText(c['To Account']);
    final fromId = x.accountId(from);
    final toId = x.accountId(to);
    final code = cellText(c['Project ID (optional)']);
    final pid = x.projectId(code);
    final issues = <String>[
      if (date == null) 'No date',
      if (amount == null) 'No amount',
      if (from == null)
        'No "from" account'
      else if (fromId == null)
        'Unknown account "$from"',
      if (to == null)
        'No "to" account'
      else if (toId == null)
        'Unknown account "$to"',
      if (code != null && pid == null) 'Unknown project "$code"',
    ];
    if (issues.isNotEmpty) return Parsed.bad(issues);
    return Parsed(
      BizTransfer(
        id: id ?? newId(),
        date: date!,
        fromId: fromId!,
        toId: toId!,
        amount: rupeesToPaise(amount!),
        projectId: pid,
        notes: cellText(c['Notes']),
      ),
    );
  }

  @override
  String? matchKey(Cells c) {
    final d = c['Date'];
    if (d is! DateTime) return null;
    return [
      norm(d),
      normalizeName(cellText(c['From Account']) ?? ''),
      normalizeName(cellText(c['To Account']) ?? ''),
      norm(cellNum(c['Amount'])),
    ].join('|');
  }

  @override
  String describe(Cells c) {
    final d = c['Date'];
    final a = cellNum(c['Amount']);
    return [
      if (d is DateTime) norm(d),
      '${cellText(c['From Account']) ?? '?'} to ${cellText(c['To Account']) ?? '?'}',
      if (a != null) formatInr(rupeesToPaise(a)),
    ].join(' · ');
  }
}

// Saving and syncing the business side. Each record travels under its own
// key (bproject:ID, bline:ID ...) so two devices can edit different records
// at once; business settings travel under "bmeta".
import '../model.dart';
import 'model.dart';

String _d(DateTime d) => dateOnly(d).toIso8601String().substring(0, 10);
DateTime _pd(String s) {
  final p = s.split('-').map(int.parse).toList();
  return DateTime.utc(p[0], p[1], p[2]);
}

DateTime? _opd(Object? s) => s == null ? null : _pd(s as String);

T _enum<T extends Enum>(List<T> values, Object? name, T fallback) =>
    values.where((v) => v.name == name).firstOrNull ?? fallback;

Map<String, Object?> _clean(Map<String, Object?> m) =>
    m..removeWhere((_, v) => v == null || (v is List && v.isEmpty));

double _pct(Object? v) => (v as num?)?.toDouble() ?? 0;
List<String> _ids(Object? v) => [...?(v as List?)?.cast<String>()];

Map<String, Object?> projectToJson(Project p) => _clean({
  'id': p.id,
  'code': p.code,
  'name': p.name,
  'company': p.company,
  'client': p.client,
  'status': p.status.name,
  'start': p.start == null ? null : _d(p.start!),
  'end': p.end == null ? null : _d(p.end!),
  'gst': p.clientGstPct == 0 ? null : p.clientGstPct,
  'tds': p.tdsPct == 0 ? null : p.tdsPct,
  'flow': p.paymentFlow,
  'fee': switch (p.fee.kind) {
    FeeKind.none => null,
    FeeKind.fixed => {'fixed': p.fee.amount},
    FeeKind.percent => {'pct': p.fee.pct},
  },
});

PartnerFee _fee(Object? j) {
  if (j is! Map) return const PartnerFee.none();
  if (j['fixed'] is int) return PartnerFee.fixed(j['fixed'] as int);
  if (j['pct'] is num) return PartnerFee.percent((j['pct'] as num).toDouble());
  return const PartnerFee.none();
}

Project projectFromJson(Map<String, Object?> j) => Project(
  id: j['id'] as String,
  code: j['code'] as String,
  name: j['name'] as String,
  company: j['company'] as String?,
  client: j['client'] as String?,
  status: _enum(ProjectStatus.values, j['status'], ProjectStatus.lead),
  start: _opd(j['start']),
  end: _opd(j['end']),
  clientGstPct: _pct(j['gst']),
  tdsPct: _pct(j['tds']),
  paymentFlow: j['flow'] as String?,
  fee: _fee(j['fee']),
);

Map<String, Object?> vendorToJson(Vendor v) => _clean({
  'id': v.id,
  'name': v.name,
  'type': v.type,
  'services': v.services,
  'contact': v.contact,
  'pay': v.paymentDetails,
  'notes': v.notes,
  'tds': v.defaultTdsPct == 0 ? null : v.defaultTdsPct,
  'section': v.tdsSection,
});

Vendor vendorFromJson(Map<String, Object?> j) => Vendor(
  id: j['id'] as String,
  name: j['name'] as String,
  type: j['type'] as String?,
  services: j['services'] as String?,
  contact: j['contact'] as String?,
  paymentDetails: j['pay'] as String?,
  notes: j['notes'] as String?,
  defaultTdsPct: _pct(j['tds']),
  tdsSection: j['section'] as String?,
);

Map<String, Object?> lineToJson(CostLine l) => _clean({
  'id': l.id,
  'project': l.projectId,
  'item': l.item,
  'vendor': l.vendorId,
  'work': l.work,
  'quote': l.quoteRef,
  'status': l.status.name,
  'cost': l.cost,
  'gst': l.vendorGstPct == 0 ? null : l.vendorGstPct,
  'markup': l.markupPct,
  'selling': l.sellingOverride,
  'notes': l.notes,
});

CostLine lineFromJson(Map<String, Object?> j) => CostLine(
  id: j['id'] as String,
  projectId: j['project'] as String,
  item: j['item'] as String,
  vendorId: j['vendor'] as String,
  work: j['work'] as String?,
  quoteRef: j['quote'] as String?,
  status: _enum(LineStatus.values, j['status'], LineStatus.quoted),
  cost: (j['cost'] as int?) ?? 0,
  vendorGstPct: _pct(j['gst']),
  markupPct: (j['markup'] as num?)?.toDouble(),
  sellingOverride: j['selling'] as int?,
  notes: j['notes'] as String?,
);

Map<String, Object?> bizAccountToJson(BizAccount a) => _clean({
  'id': a.id,
  'name': a.name,
  'holder': a.holder,
  'ownership': a.ownership.name,
  'usedFor': a.usedFor,
  'bank': a.bank,
  'last4': a.last4,
  'ledger': a.ledgerAccountId,
});

BizAccount bizAccountFromJson(Map<String, Object?> j) => BizAccount(
  id: j['id'] as String,
  name: j['name'] as String,
  holder: j['holder'] as String?,
  ownership: _enum(Ownership.values, j['ownership'], Ownership.own),
  usedFor: j['usedFor'] as String?,
  bank: j['bank'] as String?,
  last4: j['last4'] as String?,
  ledgerAccountId: j['ledger'] as String?,
);

Map<String, Object?> receiptToJson(ClientReceipt r) => _clean({
  'id': r.id,
  'project': r.projectId,
  'date': _d(r.date),
  'amount': r.amount,
  'account': r.accountId,
  'desc': r.description.isEmpty ? null : r.description,
  'invoice': r.invoiceNo,
  'mode': r.mode,
  'notes': r.notes,
  'base': r.invoiceBase,
  'gst': r.gstPct == 0 ? null : r.gstPct,
  'tds': r.tdsPct == 0 ? null : r.tdsPct,
  'ledger': r.ledgerTxnIds,
});

ClientReceipt receiptFromJson(Map<String, Object?> j) => ClientReceipt(
  id: j['id'] as String,
  projectId: j['project'] as String,
  date: _pd(j['date'] as String),
  amount: j['amount'] as int,
  accountId: j['account'] as String,
  description: (j['desc'] as String?) ?? '',
  invoiceNo: j['invoice'] as String?,
  mode: j['mode'] as String?,
  notes: j['notes'] as String?,
  invoiceBase: j['base'] as int?,
  gstPct: _pct(j['gst']),
  tdsPct: _pct(j['tds']),
  ledgerTxnIds: _ids(j['ledger']),
);

Map<String, Object?> vendorPaymentToJson(VendorPayment p) => _clean({
  'id': p.id,
  'project': p.projectId,
  'date': _d(p.date),
  'vendor': p.vendorId,
  'line': p.lineId,
  'milestone': p.milestone,
  'base': p.base,
  'gst': p.gstPct == 0 ? null : p.gstPct,
  'tds': p.tdsPct == 0 ? null : p.tdsPct,
  'account': p.accountId,
  'invoice': p.vendorInvoiceNo,
  'notes': p.notes,
  'ledger': p.ledgerTxnIds,
});

VendorPayment vendorPaymentFromJson(Map<String, Object?> j) => VendorPayment(
  id: j['id'] as String,
  projectId: j['project'] as String?,
  date: _pd(j['date'] as String),
  vendorId: j['vendor'] as String,
  lineId: j['line'] as String?,
  milestone: j['milestone'] as String?,
  base: j['base'] as int,
  gstPct: _pct(j['gst']),
  tdsPct: _pct(j['tds']),
  accountId: j['account'] as String,
  vendorInvoiceNo: j['invoice'] as String?,
  notes: j['notes'] as String?,
  ledgerTxnIds: _ids(j['ledger']),
);

Map<String, Object?> bizTransferToJson(BizTransfer t) => _clean({
  'id': t.id,
  'date': _d(t.date),
  'from': t.fromId,
  'to': t.toId,
  'amount': t.amount,
  'project': t.projectId,
  'notes': t.notes,
  'ledger': t.ledgerTxnIds,
});

BizTransfer bizTransferFromJson(Map<String, Object?> j) => BizTransfer(
  id: j['id'] as String,
  date: _pd(j['date'] as String),
  fromId: j['from'] as String,
  toId: j['to'] as String,
  amount: j['amount'] as int,
  projectId: j['project'] as String?,
  notes: j['notes'] as String?,
  ledgerTxnIds: _ids(j['ledger']),
);

Map<String, Object?> expenseToJson(ProjectExpense e) => _clean({
  'id': e.id,
  'project': e.projectId,
  'date': _d(e.date),
  'item': e.item,
  'category': e.category,
  'amount': e.amount,
  'billable': e.billable ? true : null,
  'account': e.accountId,
  'paidBy': e.paidBy,
  'reimbursed': e.reimbursed ? true : null,
  'notes': e.notes,
  'ledger': e.ledgerTxnIds,
});

ProjectExpense expenseFromJson(Map<String, Object?> j) => ProjectExpense(
  id: j['id'] as String,
  projectId: j['project'] as String,
  date: _pd(j['date'] as String),
  item: j['item'] as String,
  category: j['category'] as String?,
  amount: j['amount'] as int,
  billable: (j['billable'] as bool?) ?? false,
  accountId: j['account'] as String,
  paidBy: j['paidBy'] as String?,
  reimbursed: (j['reimbursed'] as bool?) ?? false,
  notes: j['notes'] as String?,
  ledgerTxnIds: _ids(j['ledger']),
);

Map<String, Object?> bizDocToJson(BizDocument d) => _clean({
  'id': d.id,
  'project': d.projectId,
  'type': d.type.name,
  'number': d.number,
  'date': d.date == null ? null : _d(d.date!),
  'amount': d.amount,
  'vendor': d.vendorId,
  'notes': d.notes,
  'due': d.dueDate == null ? null : _d(d.dueDate!),
});

BizDocument bizDocFromJson(Map<String, Object?> j) => BizDocument(
  id: j['id'] as String,
  projectId: j['project'] as String,
  type: _enum(DocType.values, j['type'], DocType.invoice),
  number: j['number'] as String,
  date: _opd(j['date']),
  amount: j['amount'] as int?,
  vendorId: j['vendor'] as String?,
  notes: j['notes'] as String?,
  dueDate: _opd(j['due']),
);

Map<String, Object?> bizMetaToJson(BusinessBook b) => {
  'gstRegistered': [...b.gstRegistered],
  'expenseCategories': [...b.expenseCategories],
  if (b.ignoredLinks.isNotEmpty) 'ignoredLinks': [...b.ignoredLinks],
  if (b.tdsDeposited.isNotEmpty) 'tdsDeposited': [...b.tdsDeposited],
  if (b.partners.isNotEmpty)
    'partners': [
      for (final t in b.partners.values)
        {
          'company': t.company,
          'payoutTds': t.payoutTdsPct,
          'holdsGst': t.holdsGst,
        },
    ],
};

void applyBizMeta(BusinessBook b, Map<String, Object?> j) {
  b.gstRegistered
    ..clear()
    ..addAll(_ids(j['gstRegistered']));
  b.ignoredLinks
    ..clear()
    ..addAll(_ids(j['ignoredLinks']));
  b.tdsDeposited
    ..clear()
    ..addAll(_ids(j['tdsDeposited']));
  b.partners
    ..clear()
    ..addAll({
      for (final t in (j['partners'] as List? ?? const []))
        if (t is Map && t['company'] is String)
          normalizeName(t['company'] as String): PartnerTerms(
            company: t['company'] as String,
            payoutTdsPct: (t['payoutTds'] as num? ?? 0.1).toDouble(),
            holdsGst: t['holdsGst'] as bool? ?? true,
          ),
    });
  final cats = _ids(j['expenseCategories']);
  if (cats.isNotEmpty) {
    b.expenseCategories
      ..clear()
      ..addAll(cats);
  }
}

/// One kind of business record: its sync key prefix, its list in the book
/// and how it turns into JSON and back.
class BizKind<T> {
  const BizKind(
    this.prefix,
    this._list,
    this._idOf,
    this._toJson,
    this._fromJson,
  );
  final String prefix;
  final List<T> Function(BusinessBook) _list;
  final String Function(T) _idOf;
  final Map<String, Object?> Function(T) _toJson;
  final T Function(Map<String, Object?>) _fromJson;

  // Only methods are used from outside, so a BizKind<Project> can sit in a
  // list of BizKind<Object> safely.

  Iterable<(String, Map<String, Object?>)> entries(BusinessBook b) =>
      _list(b).map((x) => ('$prefix:${_idOf(x)}', _toJson(x)));

  List<Map<String, Object?>> jsonList(BusinessBook b) => [
    for (final x in _list(b)) _toJson(x),
  ];

  void addJson(BusinessBook b, Map<String, Object?> data) =>
      _list(b).add(_fromJson(data));

  /// Puts (or with null, removes) the record with [id].
  void apply(BusinessBook b, String id, Map<String, Object?>? data) {
    final l = _list(b);
    final i = l.indexWhere((x) => _idOf(x) == id);
    if (data == null) {
      if (i >= 0) l.removeAt(i);
      return;
    }
    final v = _fromJson(data);
    if (i >= 0) {
      l[i] = v;
    } else {
      l.add(v);
    }
  }
}

final bizKinds = <BizKind<Object>>[
  BizKind<Project>(
    'bproject',
    (b) => b.projects,
    (x) => x.id,
    projectToJson,
    projectFromJson,
  ),
  BizKind<Vendor>(
    'bvendor',
    (b) => b.vendors,
    (x) => x.id,
    vendorToJson,
    vendorFromJson,
  ),
  BizKind<CostLine>(
    'bline',
    (b) => b.lines,
    (x) => x.id,
    lineToJson,
    lineFromJson,
  ),
  BizKind<BizAccount>(
    'baccount',
    (b) => b.accounts,
    (x) => x.id,
    bizAccountToJson,
    bizAccountFromJson,
  ),
  BizKind<ClientReceipt>(
    'breceipt',
    (b) => b.receipts,
    (x) => x.id,
    receiptToJson,
    receiptFromJson,
  ),
  BizKind<VendorPayment>(
    'bpay',
    (b) => b.payments,
    (x) => x.id,
    vendorPaymentToJson,
    vendorPaymentFromJson,
  ),
  BizKind<BizTransfer>(
    'btransfer',
    (b) => b.transfers,
    (x) => x.id,
    bizTransferToJson,
    bizTransferFromJson,
  ),
  BizKind<ProjectExpense>(
    'bexpense',
    (b) => b.expenses,
    (x) => x.id,
    expenseToJson,
    expenseFromJson,
  ),
  BizKind<BizDocument>(
    'bdoc',
    (b) => b.documents,
    (x) => x.id,
    bizDocToJson,
    bizDocFromJson,
  ),
];

BizKind<Object>? bizKindFor(String prefix) =>
    bizKinds.where((k) => k.prefix == prefix).firstOrNull;

/// The key a record syncs under, e.g. "bproject:proj-hcl-001".
String bizKeyOf(Object record) {
  final prefix = switch (record) {
    Project() => 'bproject',
    Vendor() => 'bvendor',
    CostLine() => 'bline',
    BizAccount() => 'baccount',
    ClientReceipt() => 'breceipt',
    VendorPayment() => 'bpay',
    BizTransfer() => 'btransfer',
    ProjectExpense() => 'bexpense',
    BizDocument() => 'bdoc',
    _ => throw ArgumentError('Not a business record: $record'),
  };
  return '$prefix:${(record as dynamic).id}';
}

Map<String, Object?> bizRecordToJson(Object record) => switch (record) {
  Project() => projectToJson(record),
  Vendor() => vendorToJson(record),
  CostLine() => lineToJson(record),
  BizAccount() => bizAccountToJson(record),
  ClientReceipt() => receiptToJson(record),
  VendorPayment() => vendorPaymentToJson(record),
  BizTransfer() => bizTransferToJson(record),
  ProjectExpense() => expenseToJson(record),
  BizDocument() => bizDocToJson(record),
  _ => throw ArgumentError('Not a business record: $record'),
};

Map<String, Object?>? businessToJson(BusinessBook b) {
  if (b.isEmpty && b.gstRegistered.isEmpty) return null;
  return {
    'meta': bizMetaToJson(b),
    for (final k in bizKinds) k.prefix: k.jsonList(b),
  };
}

BusinessBook businessFromJson(Map<String, Object?>? j) {
  final b = BusinessBook();
  if (j == null) return b;
  final meta = j['meta'];
  if (meta is Map) applyBizMeta(b, meta.cast<String, Object?>());
  for (final k in bizKinds) {
    for (final x in (j[k.prefix] as List?) ?? const []) {
      k.addJson(b, (x as Map).cast<String, Object?>());
    }
  }
  return b;
}

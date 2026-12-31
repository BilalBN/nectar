import 'book.dart';
import 'business/codec.dart';
import 'companies.dart';
import 'statement/statement.dart';
import 'files.dart';
import 'model.dart';
import 'validate.dart';

/// Version of the saved file layout. Bump when the shape changes and add a
/// migration in [bookFromJson].
const bookFormatVersion = 1;

String _d(DateTime d) => dateOnly(d).toIso8601String().substring(0, 10);
DateTime _pd(String s) {
  final p = DateTime.parse(s);
  return DateTime.utc(p.year, p.month, p.day);
}

T _enum<T extends Enum>(List<T> values, Object? name, T fallback) =>
    values.where((v) => v.name == name).firstOrNull ?? fallback;

Map<String, Object?> _clean(Map<String, Object?> m) =>
    m..removeWhere((_, v) => v == null);

Map<String, Object?> accountToJson(Account a) => _clean({
  'id': a.id,
  'name': a.name,
  'kind': a.kind.name,
  'aliases': a.aliases.isEmpty ? null : a.aliases,
  'ownership': a.ownership.name,
  'holder': a.holder,
  'last4': a.last4,
  'opening': a.openingBalance,
  'limit': a.cardLimit,
  'statementDay': a.statementDay,
  'dueDay': a.dueDay,
  'archived': a.archived ? true : null,
});

Account accountFromJson(Map<String, Object?> j) => Account(
  id: j['id'] as String,
  name: j['name'] as String,
  kind: _enum(AccountKind.values, j['kind'], AccountKind.bank),
  aliases: [...?(j['aliases'] as List?)?.cast<String>()],
  ownership: _enum(Ownership.values, j['ownership'], Ownership.own),
  holder: j['holder'] as String?,
  last4: j['last4'] as String?,
  openingBalance: (j['opening'] as int?) ?? 0,
  cardLimit: j['limit'] as int?,
  statementDay: j['statementDay'] as int?,
  dueDay: j['dueDay'] as int?,
  archived: (j['archived'] as bool?) ?? false,
);

Map<String, Object?> partyToJson(Party p) => _clean({
  'id': p.id,
  'name': p.name,
  'kind': p.kind.name,
  'linkedAccount': p.linkedAccountId,
  'openingTheyOwe': p.openingTheyOwe == 0 ? null : p.openingTheyOwe,
  'openingIOwe': p.openingIOwe == 0 ? null : p.openingIOwe,
  'notes': p.notes,
  'archived': p.archived ? true : null,
});

Party partyFromJson(Map<String, Object?> j) => Party(
  id: j['id'] as String,
  name: j['name'] as String,
  kind: _enum(PartyKind.values, j['kind'], PartyKind.person),
  linkedAccountId: j['linkedAccount'] as String?,
  openingTheyOwe: (j['openingTheyOwe'] as int?) ?? 0,
  openingIOwe: (j['openingIOwe'] as int?) ?? 0,
  notes: j['notes'] as String?,
  archived: (j['archived'] as bool?) ?? false,
);

Map<String, Object?> txnToJson(Txn t) => _clean({
  'id': t.id,
  'date': _d(t.date),
  'type': t.type.name,
  'amount': t.amount,
  'account': t.accountId,
  'to': t.toAccountId,
  'desc': t.description.isEmpty ? null : t.description,
  'category': t.category,
  'entity': t.entity,
  'claim': t.claim == Claim.none ? null : t.claim.name,
  'party': t.partyId,
  'notes': t.notes,
  'source': t.source.name,
  'sheetRef': t.sheetRef,
  'biz': t.business == null ? null : bizTagToJson(t.business!),
  'claimAmt': t.claimAmount,
});

Map<String, Object?> bizTagToJson(BizTag b) => _clean({
  'kind': b.kind.name,
  'project': b.projectId,
  'vendor': b.vendorId,
  'line': b.lineId,
  'gst': b.gstPct == 0 ? null : b.gstPct,
  'tds': b.tdsPct == 0 ? null : b.tdsPct,
  'base': b.invoiceBase,
  'billable': b.billable ? true : null,
  'category': b.expenseCategory,
  'milestone': b.milestone,
  'doc': b.docNo,
  'was': b.wasType?.name,
  'company': b.company,
  'account': b.account,
});

BizTag bizTagFromJson(Map<String, Object?> j) => BizTag(
  kind: _enum(BizTagKind.values, j['kind'], BizTagKind.vendorPayment),
  projectId: j['project'] as String?,
  vendorId: j['vendor'] as String?,
  lineId: j['line'] as String?,
  gstPct: (j['gst'] as num?)?.toDouble() ?? 0,
  tdsPct: (j['tds'] as num?)?.toDouble() ?? 0,
  invoiceBase: j['base'] as int?,
  billable: (j['billable'] as bool?) ?? false,
  expenseCategory: j['category'] as String?,
  milestone: j['milestone'] as String?,
  docNo: j['doc'] as String?,
  wasType: j['was'] == null
      ? null
      : _enum(TxnType.values, j['was'], TxnType.lent),
  company: j['company'] as String?,
  account: j['account'] as String?,
);

Txn txnFromJson(Map<String, Object?> j) => Txn(
  id: j['id'] as String,
  date: _pd(j['date'] as String),
  type: _enum(TxnType.values, j['type'], TxnType.expense),
  amount: j['amount'] as int,
  accountId: j['account'] as String,
  toAccountId: j['to'] as String?,
  description: (j['desc'] as String?) ?? '',
  category: j['category'] as String?,
  entity: j['entity'] as String?,
  claim: _enum(Claim.values, j['claim'], Claim.none),
  partyId: j['party'] as String?,
  notes: j['notes'] as String?,
  source: _enum(TxnSource.values, j['source'], TxnSource.typed),
  sheetRef: j['sheetRef'] as String?,
  business: j['biz'] is Map
      ? bizTagFromJson((j['biz'] as Map).cast<String, Object?>())
      : null,
  claimAmount: j['claimAmt'] as int?,
);

Map<String, Object?> recurringToJson(Recurring r) => _clean({
  'id': r.id,
  'name': r.name,
  'match': r.matchWords,
  'amount': r.amount,
  'day': r.dayOfMonth,
  'account': r.accountId,
  'type': r.type.name,
  'category': r.category,
  'entity': r.entity,
  'party': r.partyId,
  if (r.paused) 'paused': true,
});

Recurring recurringFromJson(Map<String, Object?> j) => Recurring(
  id: j['id'] as String,
  name: j['name'] as String,
  matchWords: [...(j['match'] as List).cast<String>()],
  amount: j['amount'] as int,
  dayOfMonth: j['day'] as int,
  accountId: j['account'] as String,
  type: _enum(TxnType.values, j['type'], TxnType.expense),
  category: j['category'] as String?,
  entity: j['entity'] as String?,
  partyId: j['party'] as String?,
  paused: j['paused'] as bool? ?? false,
);

Map<String, Object?> _rawToJson(RawEntry r) => _clean({
  'date': r.date == null ? null : _d(r.date!),
  'type': r.type,
  'amount': r.amount,
  'account': r.account,
  'to': r.toAccount,
  'desc': r.description,
  'category': r.category,
  'entity': r.entity,
  'claim': r.claim,
  'party': r.party,
  'notes': r.notes,
  'ref': r.ref,
});

RawEntry _rawFromJson(Map<String, Object?> j) => RawEntry(
  date: j['date'] == null ? null : _pd(j['date'] as String),
  type: j['type'] as String?,
  amount: j['amount'] as num?,
  account: j['account'] as String?,
  toAccount: j['to'] as String?,
  description: j['desc'] as String?,
  category: j['category'] as String?,
  entity: j['entity'] as String?,
  claim: j['claim'] as String?,
  party: j['party'] as String?,
  notes: j['notes'] as String?,
  ref: j['ref'] as String?,
);

Map<String, Object?> bookToJson(NectarBook b) => {
  'format': bookFormatVersion,
  'startDate': _d(b.startDate),
  'monthlyLimit': b.monthlyLimit,
  'entities': b.entities,
  'companies': b.companies.isEmpty ? null : b.companies.toJson(),
  'layouts': b.layouts.isEmpty
      ? null
      : [for (final l in b.layouts.values) l.toJson()],
  'ownerNames': b.ownerNames.isEmpty ? null : b.ownerNames,
  'categories': [
    for (final c in b.categories)
      _clean({'name': c.name, 'limit': c.monthlyLimit}),
  ],
  'accounts': [for (final a in b.accounts) accountToJson(a)],
  'parties': [for (final p in b.parties) partyToJson(p)],
  'recurring': [for (final r in b.recurring) recurringToJson(r)],
  'txns': [for (final t in b.txns) txnToJson(t)],
  'review': [
    for (final r in b.review)
      {
        'id': r.id,
        'source': r.source,
        'raw': _rawToJson(r.raw),
        'issues': [
          for (final i in r.issues) {'field': i.field, 'message': i.message},
        ],
      },
  ],
  'statements': [
    for (final s in b.statements)
      _clean({
        'card': s.cardId,
        'date': _d(s.date),
        'total': s.total,
        'due': s.dueDate == null ? null : _d(s.dueDate!),
      }),
  ],
  'actuals': [
    for (final a in b.actuals.values)
      {'account': a.accountId, 'amount': a.amount, 'asOf': _d(a.asOf)},
  ],
  'business': ?businessToJson(b.business),
  if (b.attachments.isNotEmpty)
    'files': [for (final a in b.attachments) attachmentToJson(a)],
  if (b.devices.isNotEmpty) 'devices': b.devices,
  if (b.recurringLinks.isNotEmpty) 'recurringLinks': b.recurringLinks,
  if (b.spendOverrides.isNotEmpty) 'spendOverrides': b.spendOverrides,
};

NectarBook bookFromJson(Map<String, Object?> j) {
  final format = j['format'] as int? ?? 0;
  if (format > bookFormatVersion) {
    throw FormatException(
      'This file was saved by a newer Nectar (format $format). Update the app.',
    );
  }
  List<Map<String, Object?>> list(String k) => [
    ...?(j[k] as List?)?.cast<Map<String, Object?>>(),
  ];
  return NectarBook(
      startDate: _pd(j['startDate'] as String),
      monthlyLimit: j['monthlyLimit'] as int?,
      entities: [...?(j['entities'] as List?)?.cast<String>()],
      ownerNames: [...?(j['ownerNames'] as List?)?.cast<String>()],
      companies: Companies.fromJson(
        (j['companies'] as Map?)?.cast<String, Object?>(),
      ),
      layouts: {
        for (final l in (j['layouts'] as List?) ?? const [])
          (l as Map)['signature'] as String: StatementLayout.fromJson(
            l.cast<String, Object?>(),
          ),
      },
      categories: [
        for (final c in list('categories'))
          Category(c['name'] as String, monthlyLimit: c['limit'] as int?),
      ],
      accounts: [for (final a in list('accounts')) accountFromJson(a)],
      parties: [for (final p in list('parties')) partyFromJson(p)],
      recurring: [for (final r in list('recurring')) recurringFromJson(r)],
      txns: [for (final t in list('txns')) txnFromJson(t)],
      review: [
        for (final r in list('review'))
          ReviewItem(
            id: r['id'] as String,
            source: (r['source'] as String?) ?? 'Sheet',
            raw: _rawFromJson(r['raw'] as Map<String, Object?>),
            issues: [
              for (final i
                  in (r['issues'] as List).cast<Map<String, Object?>>())
                Issue(i['field'] as String, i['message'] as String),
            ],
          ),
      ],
      statements: [
        for (final s in list('statements'))
          CardStatement(
            cardId: s['card'] as String,
            date: _pd(s['date'] as String),
            total: s['total'] as int,
            dueDate: s['due'] == null ? null : _pd(s['due'] as String),
          ),
      ],
      business: businessFromJson(
        (j['business'] as Map?)?.cast<String, Object?>(),
      ),
      attachments: [for (final a in list('files')) attachmentFromJson(a)],
      actuals: {
        for (final a in list('actuals'))
          a['account'] as String: ActualBalance(
            a['account'] as String,
            a['amount'] as int,
            _pd(a['asOf'] as String),
          ),
      },
    )
    ..recurringLinks.addAll({
      for (final e in ((j['recurringLinks'] as Map?) ?? const {}).entries)
        e.key as String: e.value as String,
    })
    ..spendOverrides.addAll({
      for (final e in ((j['spendOverrides'] as Map?) ?? const {}).entries)
        e.key as String: e.value as bool,
    })
    ..devices.addAll({
      for (final e in ((j['devices'] as Map?) ?? const {}).entries)
        e.key as String: (e.value as Map).cast<String, Object?>(),
    });
}

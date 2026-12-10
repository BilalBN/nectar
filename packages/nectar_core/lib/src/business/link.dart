// Keeps the business side and your personal ledger telling the same story.
// When a business account is the same as one in your ledger (your HDFC, your
// IndusInd card), every business payment through it should also be a ledger
// entry. This finds the pairs, the near-misses and the gaps. Nothing changes
// until you approve it.
import '../book.dart';
import '../ids.dart';
import '../model.dart';
import '../money.dart';
import 'codec.dart';
import 'model.dart';

enum MovementKind { receipt, vendorPayment, expense, transfer }

/// Money that moved through a business account linked to the ledger.
class BizMovement {
  BizMovement({
    required this.kind,
    required this.record,
    required this.date,
    required this.amount,
    required this.label,
    this.fromLedger,
    this.toLedger,
    this.names = const [],
    this.company,
  });

  final MovementKind kind;

  /// The receipt, vendor payment, expense or transfer.
  final Object record;
  final DateTime date;

  /// What hit the bank: received, net paid, expense, transfer amount.
  final Paise amount;
  final String label;

  /// Ledger accounts money left from / arrived in (null when the business
  /// account isn't one of yours in the ledger).
  final String? fromLedger, toLedger;

  /// Vendor, project and client names, to recognise the ledger entry.
  final List<String> names;
  final String? company;

  String get key => bizKeyOf(record);

  List<String> get linkedIds => switch (record) {
    ClientReceipt(:final ledgerTxnIds) => ledgerTxnIds,
    VendorPayment(:final ledgerTxnIds) => ledgerTxnIds,
    ProjectExpense(:final ledgerTxnIds) => ledgerTxnIds,
    BizTransfer(:final ledgerTxnIds) => ledgerTxnIds,
    _ => const [],
  };

  /// The same record, linked to [txnIds].
  Object linkedTo(List<String> txnIds) => switch (record) {
    final ClientReceipt r => r.copyWith(ledgerTxnIds: txnIds),
    final VendorPayment p => p.copyWith(ledgerTxnIds: txnIds),
    final ProjectExpense e => e.copyWith(ledgerTxnIds: txnIds),
    final BizTransfer t => t.copyWith(ledgerTxnIds: txnIds),
    _ => record,
  };
}

/// Every business movement through accounts you keep in the ledger.
List<BizMovement> ledgerMovements(BusinessBook b) {
  String? ledgerOf(String accountId) => b.account(accountId)?.ledgerAccountId;
  String code(String? projectId) => b.project(projectId)?.code ?? '';
  final out = <BizMovement>[];

  for (final r in b.receipts) {
    final to = ledgerOf(r.accountId);
    if (to == null) continue;
    final p = b.project(r.projectId);
    out.add(
      BizMovement(
        kind: MovementKind.receipt,
        record: r,
        date: r.date,
        amount: r.amount,
        toLedger: to,
        label:
            'From ${p?.client ?? 'client'} for ${code(r.projectId)}'
            '${r.description.isEmpty ? '' : ': ${r.description}'}',
        names: [?p?.client, ?p?.name, ?p?.code],
        company: p?.company,
      ),
    );
  }
  for (final v in b.payments) {
    final from = ledgerOf(v.accountId);
    if (from == null) continue;
    final p = b.project(v.projectId);
    final vendor = b.vendor(v.vendorId)?.name ?? 'vendor';
    final line = b.line(v.lineId)?.item;
    out.add(
      BizMovement(
        kind: MovementKind.vendorPayment,
        record: v,
        date: v.date,
        amount: v.net,
        fromLedger: from,
        label:
            'Paid $vendor for ${code(v.projectId)}'
            '${line == null ? '' : ' $line'}',
        names: [vendor, ?line, ?p?.name, ?p?.code],
        company: p?.company,
      ),
    );
  }
  for (final e in b.expenses) {
    final from = ledgerOf(e.accountId);
    if (from == null) continue;
    final p = b.project(e.projectId);
    out.add(
      BizMovement(
        kind: MovementKind.expense,
        record: e,
        date: e.date,
        amount: e.amount,
        fromLedger: from,
        label: '${code(e.projectId)} ${e.item}',
        names: [e.item, ?p?.name, ?p?.code],
        company: p?.company,
      ),
    );
  }
  for (final t in b.transfers) {
    final from = ledgerOf(t.fromId);
    final to = ledgerOf(t.toId);
    if (from == null && to == null) continue;
    out.add(
      BizMovement(
        kind: MovementKind.transfer,
        record: t,
        date: t.date,
        amount: t.amount,
        fromLedger: from,
        toLedger: to,
        label:
            '${b.account(t.fromId)?.name ?? '?'} to '
            '${b.account(t.toId)?.name ?? '?'}',
        names: [?b.account(t.fromId)?.holder, ?b.account(t.toId)?.holder],
        company: b.project(t.projectId)?.company,
      ),
    );
  }
  out.sort((a, b) => a.date.compareTo(b.date));
  return out;
}

enum LinkKind {
  /// Same money in both: link them.
  match,

  /// Looks like the same payment but the amounts differ.
  amountDiffers,

  /// In the business records, not in the ledger: add it?
  missing,

  /// A business-looking ledger entry nothing on the business side explains.
  onlyInLedger,

  /// Linked, and both still agree.
  linked,

  /// Linked, but one side was changed since: amounts or dates now differ.
  drifted,
}

class LinkSuggestion {
  LinkSuggestion(this.kind, {this.movement, this.txn, this.proposed});
  final LinkKind kind;
  final BizMovement? movement;

  /// The ledger entry it pairs with (or the lone one, for onlyInLedger).
  final Txn? txn;

  /// For [LinkKind.missing]: the ledger entry Nectar would add.
  final Txn? proposed;

  /// Ledger minus business (for amountDiffers / drifted).
  Paise get difference =>
      txn == null || movement == null ? 0 : txn!.amount - movement!.amount;

  /// What dismissing it remembers.
  String get ignoreKey => movement?.key ?? 'txn:${txn!.id}';
}

/// How a ledger entry moves money on [accountId]: +1 in, -1 out, 0 none.
int _direction(Txn t, String accountId) {
  if (t.type == TxnType.transfer) {
    if (t.accountId == accountId) return -1;
    if (t.toAccountId == accountId) return 1;
    return 0;
  }
  if (t.accountId != accountId) return 0;
  if (t.type.isInflow) return 1;
  if (t.type.isOutflow) return -1;
  return 0;
}

bool _fits(Txn t, BizMovement m) {
  if (m.fromLedger != null && m.toLedger != null) {
    return t.type == TxnType.transfer &&
        t.accountId == m.fromLedger &&
        t.toAccountId == m.toLedger;
  }
  if (m.fromLedger != null) return _direction(t, m.fromLedger!) == -1;
  return _direction(t, m.toLedger!) == 1;
}

final _word = RegExp(r'[a-z0-9]{3,}');
const _skip = {
  'the', 'and', 'for', 'payment', 'paid', 'advance', 'from', 'with', //
  'design', 'project', 'phase', 'account', 'bank', 'savings', 'current',
};

Set<String> _words(Iterable<String> s) => {
  for (final x in s)
    for (final m in _word.allMatches(x.toLowerCase()))
      if (!_skip.contains(m[0])) m[0]!,
};

/// Ledger categories that mean "this was business money".
const businessCategories = {'Client or Vendor Payment'};

/// The ledger entry Nectar would add for a business movement.
Txn proposedTxn(BizMovement m, {String? partyId}) {
  final both = m.fromLedger != null && m.toLedger != null;
  return Txn(
    id: newId(),
    date: m.date,
    type: both
        ? TxnType.transfer
        : m.toLedger != null
        ? TxnType.income
        : TxnType.expense,
    amount: m.amount,
    accountId: m.fromLedger ?? m.toLedger!,
    toAccountId: both ? m.toLedger : null,
    description: m.label,
    category: both
        ? null
        : m.kind == MovementKind.expense
        ? null
        : 'Client or Vendor Payment',
    entity: m.company,
    claim: m.kind == MovementKind.receipt || both || m.company == null
        ? Claim.none
        : Claim.toClaim,
    partyId: partyId,
    notes: 'From the business side',
  );
}

/// Pairs business movements with ledger entries. [window] is how many days
/// apart the two dates may be.
List<LinkSuggestion> suggestLinks(NectarBook book, {int window = 4}) {
  final b = book.business;
  final moves = ledgerMovements(b);
  final byId = {for (final t in book.txns) t.id: t};
  final taken = <String>{
    for (final m in moves) ...m.linkedIds.where(byId.containsKey),
  };
  final out = <LinkSuggestion>[];

  bool near(Txn t, BizMovement m) =>
      t.date.difference(m.date).inDays.abs() <= window;

  // Already linked: still agree?
  for (final m in moves.where((m) => m.linkedIds.any(byId.containsKey))) {
    final ts = [for (final id in m.linkedIds) ?byId[id]];
    final total = ts.fold<Paise>(0, (a, t) => a + t.amount);
    final same = total == m.amount && ts.every((t) => near(t, m));
    out.add(
      LinkSuggestion(
        same ? LinkKind.linked : LinkKind.drifted,
        movement: m,
        txn: ts.first,
      ),
    );
  }

  final open = moves.where((m) => !m.linkedIds.any(byId.containsKey));
  final candidates = book.txns.where((t) => !taken.contains(t.id)).toList();

  // Exact amounts first, closest date wins, so a near-miss never steals a
  // true pair.
  final matched = <BizMovement>{};
  for (final m in open) {
    Txn? best;
    for (final t in candidates) {
      if (taken.contains(t.id) || t.amount != m.amount) continue;
      if (!near(t, m) || !_fits(t, m)) continue;
      if (best == null ||
          t.date.difference(m.date).inDays.abs() <
              best.date.difference(m.date).inDays.abs()) {
        best = t;
      }
    }
    if (best != null) {
      taken.add(best.id);
      matched.add(m);
      out.add(LinkSuggestion(LinkKind.match, movement: m, txn: best));
    }
  }

  for (final m in open.where((m) => !matched.contains(m))) {
    if (b.ignoredLinks.contains(m.key)) continue;
    // The ledger can't have what happened before it started.
    if (m.date.isBefore(book.startDate)) continue;
    final mw = _words(m.names);
    Txn? similar;
    for (final t in candidates) {
      if (taken.contains(t.id) || !near(t, m) || !_fits(t, m)) continue;
      final tw = _words([
        t.description,
        ?book.parties.where((p) => p.id == t.partyId).firstOrNull?.name,
      ]);
      if (tw.intersection(mw).isNotEmpty) {
        similar = t;
        break;
      }
    }
    if (similar != null) {
      taken.add(similar.id);
      out.add(
        LinkSuggestion(LinkKind.amountDiffers, movement: m, txn: similar),
      );
    } else {
      out.add(
        LinkSuggestion(LinkKind.missing, movement: m, proposed: proposedTxn(m)),
      );
    }
  }

  // Business-looking ledger entries on linked accounts that nothing explains.
  final linkedLedger = {for (final a in b.accounts) ?a.ledgerAccountId};
  final vendorWords = _words(b.vendors.map((v) => v.name));
  for (final t in candidates) {
    if (taken.contains(t.id) || b.ignoredLinks.contains('txn:${t.id}')) {
      continue;
    }
    if (!linkedLedger.contains(t.accountId)) continue;
    if (t.date.isBefore(_earliest(moves) ?? t.date)) continue;
    final looksBusiness =
        businessCategories.contains(t.category) ||
        _words([t.description]).intersection(vendorWords).isNotEmpty;
    if (looksBusiness) {
      out.add(LinkSuggestion(LinkKind.onlyInLedger, txn: t));
    }
  }
  return out;
}

DateTime? _earliest(List<BizMovement> moves) =>
    moves.isEmpty ? null : moves.first.date.subtract(const Duration(days: 7));

/// Business ledger accounts that look like ledger accounts: same last four
/// digits, or the same bank and holder.
Map<String, String> suggestAccountLinks(NectarBook book) {
  final out = <String, String>{};
  for (final ba in book.business.accounts) {
    // Company accounts aren't in a personal ledger.
    if (ba.ledgerAccountId != null || ba.ownership == Ownership.company) {
      continue;
    }
    final words = _words([ba.name, ?ba.bank]);
    Account? best;
    var bestScore = 0;
    var tie = false;
    final isCard = RegExp(
      r'credit|card',
      caseSensitive: false,
    ).hasMatch(ba.name);
    for (final a in book.accounts.where((a) => !a.archived)) {
      final aw = _words([a.name, ...a.aliases]);
      if (aw.intersection(words).isEmpty && a.last4 != ba.last4) continue;
      var score = 0;
      if ((a.kind == AccountKind.creditCard) == isCard) score += 1;
      if (ba.last4 != null && a.last4 == ba.last4) score += 3;
      score += aw.intersection(words).length;
      if (score > bestScore) {
        bestScore = score;
        best = a;
        tie = false;
      } else if (score == bestScore && score > 0) {
        tie = true;
      }
    }
    if (best != null && !tie) out[ba.id] = best.id;
  }
  return out;
}

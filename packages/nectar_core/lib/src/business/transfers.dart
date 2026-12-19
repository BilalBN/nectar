// Money moved between business accounts when one side (or both) is an
// account in your ledger: "Srilekshmi forwarded the IBM money to Nisakka's
// account". The ledger gets one entry for it, tagged, so your personal
// balance and the business side agree and nothing is counted twice.
import '../book.dart';
import '../model.dart';
import 'effective.dart';
import 'model.dart';
import 'tagging.dart';

/// The ledger account a business account id stands for: `ledger:<id>`, or
/// a tracker account set as the same account as one in your ledger.
String? ledgerAccountFor(BusinessBook b, String bizAccountId) =>
    ledgerIdOf(bizAccountId) ??
    b.accounts.where((a) => a.id == bizAccountId).firstOrNull?.ledgerAccountId;

/// A business account's name, whichever kind of id it is.
String bizAccountName(NectarBook book, String id) {
  final l = ledgerIdOf(id);
  if (l != null) return book.account(l)?.name ?? '?';
  return book.business.account(id)?.name ?? '?';
}

/// The tag a transfer gives its ledger entry.
BizTag transferTag(NectarBook book, BizTransfer t) {
  final b = book.business;
  final from = ledgerAccountFor(b, t.fromId);
  final to = ledgerAccountFor(b, t.toId);
  final notes = t.notes?.trim();
  return BizTag(
    kind: BizTagKind.transfer,
    projectId: t.projectId,
    account: from != null && to != null
        ? null
        : (from == null ? t.fromId : t.toId),
    milestone: notes == null || notes.isEmpty ? null : notes,
  );
}

/// The ledger entry for [t], or null when neither side is in your ledger.
/// With [old], that entry is updated: its date, amount and accounts follow
/// the transfer; what you wrote on it stays.
Txn? ledgerEntryForTransfer(
  NectarBook book,
  BizTransfer t, {
  required String id,
  Txn? old,
}) {
  final b = book.business;
  final from = ledgerAccountFor(b, t.fromId);
  final to = ledgerAccountFor(b, t.toId);
  if (from == null && to == null) return null;
  final both = from != null && to != null;
  final type = both
      ? TxnType.transfer
      : (to != null ? TxnType.income : TxnType.expense);
  final project = b.project(t.projectId);
  final tag = transferTag(book, t).copyWith(wasType: old?.business?.wasType);
  if (old != null) {
    return old.copyWith(
      date: t.date,
      amount: t.amount,
      type: type,
      accountId: both ? from : (to ?? from),
      toAccountId: both ? to : null,
      clearToAccount: !both,
      business: tag,
      category: both ? null : old.category ?? businessCategory,
    );
  }
  final what = [
    if (project != null) project.name,
    if (to == null) 'to ${bizAccountName(book, t.toId)}',
    if (from == null) 'from ${bizAccountName(book, t.fromId)}',
    if (both && project == null) 'Business money',
  ].join(' - ');
  return Txn(
    id: id,
    date: t.date,
    type: type,
    amount: t.amount,
    accountId: both ? from : (to ?? from)!,
    toAccountId: both ? to : null,
    description: what,
    category: both ? null : businessCategory,
    entity: project?.company,
    notes: tag.milestone,
    business: tag,
  );
}

/// Tags an entry you already typed as [t]: nothing else on it changes, so
/// a debt recorded on it (a transfer with a person) stays a debt.
Txn tagAsTransfer(NectarBook book, Txn entry, BizTransfer t) =>
    entry.copyWith(business: transferTag(book, t));

/// A business-only transfer that touches your ledger and isn't in it yet,
/// with the ledger entry that's probably the same money, if there is one.
class TransferTodo {
  TransferTodo(this.transfer, this.match);
  final BizTransfer transfer;
  final Txn? match;
}

/// What marks a transfer you chose to keep only on the business side.
String keepTransferKey(BizTransfer t) => 'keepx:${t.id}';

/// Transfers recorded on the business side that move money into or out of
/// an account in your ledger, from the day your ledger starts.
List<TransferTodo> transferTodos(NectarBook book) {
  final b = book.business;
  final taken = <String>{
    for (final t in book.txns)
      if (t.business != null) t.id,
  };
  final out = <TransferTodo>[];
  final todo = [...b.transfers]..sort((x, y) => x.date.compareTo(y.date));
  for (final t in todo) {
    if (b.ignoredLinks.contains(keepTransferKey(t))) continue;
    final from = ledgerAccountFor(b, t.fromId);
    final to = ledgerAccountFor(b, t.toId);
    if (from == null && to == null) continue;
    if (t.date.isBefore(book.startDate)) continue;
    bool fits(Txn x) {
      if (taken.contains(x.id) || x.amount != t.amount) return false;
      if (x.date.difference(t.date).inDays.abs() > 7) return false;
      if (from != null && to != null) {
        return x.type == TxnType.transfer &&
            x.accountId == from &&
            x.toAccountId == to;
      }
      if (to != null) return x.accountId == to && x.type.isInflow;
      return x.accountId == from &&
          x.type.isOutflow &&
          x.type != TxnType.transfer;
    }

    final cands = book.txns.where(fits).toList()
      ..sort(
        (x, y) => x.date
            .difference(t.date)
            .inDays
            .abs()
            .compareTo(y.date.difference(t.date).inDays.abs()),
      );
    final match = cands.firstOrNull;
    if (match != null) taken.add(match.id);
    out.add(TransferTodo(t, match));
  }
  return out;
}

// Regular payments (EMIs, SIPs, subscriptions): which entry pays which.
//
// No special words needed. An entry counts as a regular payment when it
// looks like it: about the same amount, the same kind (expense, transfer…),
// and at least one of the same category, the same account or a match word,
// near its day of the month. When several plans look alike (five ₹2,000
// SIPs), each entry goes to the closest by day, and each plan takes one
// entry a month. You can always say which one it is (recurringLinks).
import 'book.dart';
import 'model.dart';
import 'money.dart';

/// How well [t] fits [r] in that month, or null if it doesn't.
/// Kinds of entry that pay the same way: an EMI may be logged as an
/// expense, a loan repaid, or money lent on someone's behalf.
const _outgoing = {TxnType.expense, TxnType.lent, TxnType.repaid};

bool _sameKind(TxnType a, TxnType b) =>
    a == b || (_outgoing.contains(a) && _outgoing.contains(b));

double? recurringScore(Recurring r, Txn t) {
  if (!_sameKind(t.type, r.type)) return null;
  final words = r.matchWords
      .map((w) => normalizeName(w))
      .where((w) => w.isNotEmpty);
  final text = normalizeName(t.description);
  final named = words.any(text.contains);
  final diff = (t.amount - r.amount).abs();
  final close = diff <= (r.amount * 0.1).round() + 100;
  final sameCategory =
      r.category != null &&
      t.category != null &&
      normalizeName(r.category!) == normalizeName(t.category!);
  final sameAccount = t.accountId == r.accountId;
  // Its words, with the amount or category to back them up ("i20" alone
  // could be petrol for the i20); or the amount with the same category; or
  // the amount from the same account when the entry has no category yet.
  final fits =
      (named && (close || sameCategory)) ||
      (close && sameCategory) ||
      (close && sameAccount && t.category == null);
  if (!fits) return null;
  final last = DateTime.utc(t.date.year, t.date.month + 1, 0).day;
  final want = r.dayOfMonth.clamp(1, last);
  final days = (t.date.day - want).abs();
  var s = 0.0;
  if (named) s += 40;
  if (close) s += diff == 0 ? 30 : 20;
  if (sameCategory) s += 15;
  if (sameAccount) s += 10;
  s += (10 - days).clamp(-10, 10).toDouble();
  return s;
}

/// For one month: entry id → the regular payment it pays.
Map<String, Recurring> matchRecurringMonth(NectarBook b, int year, int month) {
  final inMonth = [
    for (final t in b.txns)
      if (t.date.year == year && t.date.month == month) t,
  ];
  final byId = {for (final r in b.recurring) r.id: r};
  final out = <String, Recurring>{};
  final taken = <String>{};
  // What you said first.
  for (final t in inMonth) {
    final link = b.recurringLinks[t.id];
    if (link == null) continue;
    final r = byId[link];
    if (r != null && !taken.contains(r.id)) {
      out[t.id] = r;
      taken.add(r.id);
    }
  }
  // Then the best fits, one entry per plan.
  final pairs = <(double, Txn, Recurring)>[];
  for (final t in inMonth) {
    if (out.containsKey(t.id) || b.recurringLinks.containsKey(t.id)) continue;
    for (final r in b.recurring) {
      if (taken.contains(r.id)) continue;
      final s = recurringScore(r, t);
      if (s != null) pairs.add((s, t, r));
    }
  }
  pairs.sort((a, c) => c.$1.compareTo(a.$1));
  for (final (_, t, r) in pairs) {
    if (out.containsKey(t.id) || taken.contains(r.id)) continue;
    out[t.id] = r;
    taken.add(r.id);
  }
  return out;
}

/// The entry that paid [r] in that month, if any.
Txn? recurringPaid(NectarBook b, Recurring r, int year, int month) {
  final m = matchRecurringMonth(b, year, month);
  for (final e in m.entries) {
    if (e.value.id == r.id) {
      return b.txns.firstWhere((t) => t.id == e.key);
    }
  }
  return null;
}

/// Which regular payment [t] counts as, if any.
Recurring? recurringFor(NectarBook b, Txn t) =>
    matchRecurringMonth(b, t.date.year, t.date.month)[t.id];

/// What a new entry (not saved yet) would count as: the best plan not
/// already paid that month.
Recurring? recurringGuess(NectarBook b, Txn t) {
  final paid = matchRecurringMonth(
    b,
    t.date.year,
    t.date.month,
  ).values.map((r) => r.id).toSet();
  Recurring? best;
  double? top;
  for (final r in b.recurring) {
    if (r.paused || paid.contains(r.id)) continue;
    final s = recurringScore(r, t);
    if (s != null && (top == null || s > top)) {
      best = r;
      top = s;
    }
  }
  return best;
}

/// What a new entry counts as: [preferred] (picked from the due list, or
/// named by its words) when it really fits and isn't paid yet that month;
/// otherwise the best guess. "SIP 2000" names every SIP set, so the words
/// alone can't decide.
Recurring? recurringChoice(NectarBook b, Txn t, String? preferred) {
  if (preferred != null) {
    final r = b.recurring.where((x) => x.id == preferred).firstOrNull;
    if (r != null &&
        recurringScore(r, t) != null &&
        recurringPaid(b, r, t.date.year, t.date.month) == null) {
      return r;
    }
  }
  return recurringGuess(b, t);
}

/// This month's state of a regular payment.
enum RecurringState { paid, due, overdue, paused }

({RecurringState state, DateTime date, Txn? paidBy}) recurringStatus(
  NectarBook b,
  Recurring r,
  DateTime today,
) {
  final last = DateTime.utc(today.year, today.month + 1, 0).day;
  final date = DateTime.utc(
    today.year,
    today.month,
    r.dayOfMonth.clamp(1, last),
  );
  final paid = recurringPaid(b, r, today.year, today.month);
  if (paid != null) {
    return (state: RecurringState.paid, date: date, paidBy: paid);
  }
  if (r.paused) {
    return (state: RecurringState.paused, date: date, paidBy: null);
  }
  final t = DateTime.utc(today.year, today.month, today.day);
  return (
    state: date.isBefore(t) ? RecurringState.overdue : RecurringState.due,
    date: date,
    paidBy: null,
  );
}

/// Everything going out of your pocket in a month: personal spending
/// (expenses less refunds, plus loan EMIs repaid) and investments. Money
/// moved between your own accounts doesn't count.
({Paise spent, Paise invested}) totalOut(NectarBook b, int year, int month) {
  var spent = 0, invested = 0;
  for (final t in b.txns) {
    if (t.date.year != year || t.date.month != month) continue;
    final personal =
        t.entity == null ||
        t.entity!.trim().isEmpty ||
        normalizeName(t.entity!) == 'personal';
    if (!personal) continue;
    final sip = t.category == 'Investment and SIP';
    if (t.type == TxnType.expense) {
      sip ? invested += t.amount : spent += t.amount;
    } else if (t.type == TxnType.refund) {
      sip ? invested -= t.amount : spent -= t.amount;
    } else if (t.type == TxnType.repaid && t.category == 'EMI and Loan') {
      spent += t.amount;
    }
  }
  return (spent: spent, invested: invested);
}

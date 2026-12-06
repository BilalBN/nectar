// Compares a bank statement with what Nectar has for that account, and
// explains the difference. Nothing here changes the book: every suggested
// fix is shown to you first.
import '../book.dart';
import '../model.dart';
import '../money.dart';
import '../quick_entry.dart';
import 'statement.dart';

enum FindingKind {
  /// On the statement and in Nectar.
  matched,

  /// On the statement, not in Nectar: add it?
  missing,

  /// In Nectar, not on the statement: wrong account, wrong date, or never
  /// happened.
  extra,

  /// Same payment in both, different amounts.
  amountDiffers,
}

class Finding {
  Finding(this.kind, {this.line, this.txn, this.suggestion});
  final FindingKind kind;
  final StatementLine? line;
  final Txn? txn;

  /// For [FindingKind.missing]: the entry Nectar would add, filled in from
  /// the narration and your history. You confirm or change it first.
  final Draft? suggestion;

  /// How much this explains of the balance gap (statement − Nectar).
  Paise get effect => switch (kind) {
    FindingKind.missing => line!.amount,
    FindingKind.extra => -_effectOn(txn!, txn!.accountId),
    FindingKind.amountDiffers => line!.amount - _signedFor(txn!, line!),
    FindingKind.matched => 0,
  };
}

/// What a transaction did to [accountId]: + money in, − money out.
Paise _effectOn(Txn t, String accountId) {
  var e = 0;
  if (t.accountId == accountId) {
    if (t.type.isInflow) e += t.amount;
    if (t.type.isOutflow) e -= t.amount;
  }
  if (t.type == TxnType.transfer && t.toAccountId == accountId) e += t.amount;
  return e;
}

Paise _signedFor(Txn t, StatementLine l) =>
    l.amount >= 0 ? t.amount : -t.amount;

/// The result of comparing one statement with one account.
class StatementReconciliation {
  StatementReconciliation({
    required this.accountId,
    required this.statement,
    required this.from,
    required this.to,
    required this.findings,
    required this.statementClosing,
    required this.nectarClosing,
    this.statementOpening,
    this.nectarOpening,
    this.skippedBeforeStart = 0,
  });

  final String accountId;
  final ReadStatement statement;

  /// The days compared: the statement's period, from your book's start date.
  final DateTime from, to;
  final List<Finding> findings;

  /// Balances at the end of [to], per the statement and per Nectar.
  final Paise? statementClosing;
  final Paise nectarClosing;

  /// Balances when your book starts (if the statement covers that day).
  final Paise? statementOpening;
  final Paise? nectarOpening;

  /// Statement rows before your book's start date, not compared.
  final int skippedBeforeStart;

  Iterable<Finding> of(FindingKind k) => findings.where((f) => f.kind == k);

  /// Statement balance − Nectar balance at the end of the period.
  Paise? get gap =>
      statementClosing == null ? null : statementClosing! - nectarClosing;

  /// Opening balance difference, if the statement covers the start date.
  Paise get openingGap => statementOpening == null || nectarOpening == null
      ? 0
      : statementOpening! - nectarOpening!;

  /// What the findings explain; anything left is unexplained.
  Paise get explained => findings.fold(openingGap, (s, f) => s + f.effect);
}

final _word = RegExp(r'[a-z]{3,}');

Set<String> _words(String s) {
  const skip = {
    'upi',
    'imps',
    'neft',
    'payment',
    'from',
    'phone',
    'transfer',
    'the',
    'and',
    'for',
    'pay',
  };
  return {
    for (final m in _word.allMatches(s.toLowerCase()))
      if (!skip.contains(m[0])) m[0]!,
  };
}

/// Compares [st] with the entries of [accountId].
StatementReconciliation reconcile(
  NectarBook book,
  String accountId,
  ReadStatement st, {
  int dayWindow = 4,
}) {
  final account = book.account(accountId)!;
  final start = dateOnly(book.startDate);
  final lines = [
    for (final l in st.lines)
      if (!dateOnly(l.date).isBefore(start)) l,
  ];
  final skipped = st.lines.length - lines.length;
  final from = lines.isEmpty ? start : dateOnly(lines.first.date);
  final to = st.to == null ? start : dateOnly(st.to!);

  final txns = [
    for (final t in book.txns)
      if (!dateOnly(t.date).isBefore(from) &&
          !dateOnly(t.date).isAfter(to) &&
          _effectOn(t, accountId) != 0)
        t,
  ];

  final usedTxn = <String>{};
  final usedLine = <int>{};
  final findings = <Finding>[];
  int days(DateTime a, DateTime b) =>
      dateOnly(a).difference(dateOnly(b)).inDays.abs();

  // 1. Same amount, same direction, within a few days. Closest date wins,
  //    then the most shared words.
  for (final l in lines) {
    Txn? best;
    var bestScore = -1.0;
    for (final t in txns) {
      if (usedTxn.contains(t.id)) continue;
      if (_effectOn(t, accountId) != l.amount) continue;
      final d = days(t.date, l.date);
      if (d > dayWindow) continue;
      final shared = _words(t.description).intersection(_words(l.narration));
      final score = (dayWindow - d) * 10 + shared.length.toDouble();
      if (score > bestScore) {
        bestScore = score;
        best = t;
      }
    }
    if (best != null) {
      usedTxn.add(best.id);
      usedLine.add(l.index);
      findings.add(Finding(FindingKind.matched, line: l, txn: best));
    }
  }

  // 2. One Nectar entry paid in two bank rows (e.g. two wallet
  //    withdrawals logged as one transfer).
  for (final t in txns) {
    if (usedTxn.contains(t.id)) continue;
    final e = _effectOn(t, accountId);
    final open = [
      for (final l in lines)
        if (!usedLine.contains(l.index) &&
            (l.amount > 0) == (e > 0) &&
            days(t.date, l.date) <= 1)
          l,
    ];
    outer:
    for (var i = 0; i < open.length; i++) {
      for (var k = i + 1; k < open.length; k++) {
        if (open[i].amount + open[k].amount != e) continue;
        final shared = _words(open[i].narration)
            .intersection(_words(open[k].narration));
        if (shared.isEmpty) continue;
        usedTxn.add(t.id);
        usedLine
          ..add(open[i].index)
          ..add(open[k].index);
        findings
          ..add(Finding(FindingKind.matched, line: open[i], txn: t))
          ..add(Finding(FindingKind.matched, line: open[k], txn: t));
        break outer;
      }
    }
  }

  // 3. Same day (±1) and the same payee words, but a different amount.
  for (final l in lines) {
    if (usedLine.contains(l.index)) continue;
    final lw = _words(l.narration);
    for (final t in txns) {
      if (usedTxn.contains(t.id)) continue;
      final e = _effectOn(t, accountId);
      if ((e > 0) != (l.amount > 0)) continue;
      if (days(t.date, l.date) > 1) continue;
      // Shared payee words, or the same day and off by paise only.
      final nearlySame =
          days(t.date, l.date) == 0 && (e - l.amount).abs() <= 100;
      if (!nearlySame && _words(t.description).intersection(lw).isEmpty) {
        continue;
      }
      usedTxn.add(t.id);
      usedLine.add(l.index);
      findings.add(Finding(FindingKind.amountDiffers, line: l, txn: t));
      break;
    }
  }

  // 4. What's left on the statement is missing from Nectar.
  final qe = book.quickEntry(clock: () => to);
  for (final l in lines) {
    if (usedLine.contains(l.index)) continue;
    findings.add(
      Finding(
        FindingKind.missing,
        line: l,
        suggestion: suggestEntry(qe, book, account, l),
      ),
    );
  }

  // 5. What's left in Nectar isn't on the statement.
  for (final t in txns) {
    if (!usedTxn.contains(t.id)) {
      findings.add(Finding(FindingKind.extra, txn: t));
    }
  }

  findings.sort((a, b) {
    final da = a.line?.date ?? a.txn!.date;
    final db = b.line?.date ?? b.txn!.date;
    return da.compareTo(db);
  });

  final nectarClosing = book.ledger.balance(accountId, upTo: to);
  final covers = st.from != null && !dateOnly(st.from!).isAfter(start);
  return StatementReconciliation(
    accountId: accountId,
    statement: st,
    from: from,
    to: to,
    findings: findings,
    statementClosing: st.balanceOn(to),
    nectarClosing: nectarClosing,
    statementOpening: covers
        ? st.balanceOn(start.subtract(const Duration(days: 1)))
        : null,
    nectarOpening: covers
        ? (account.isCard ? -account.openingBalance : account.openingBalance)
        : null,
    skippedBeforeStart: skipped,
  );
}

/// The entry Nectar would add for a statement row: the bank's narration,
/// shortened, read like a typed sentence, then fitted to this account.
Draft suggestEntry(
  QuickEntry qe,
  NectarBook book,
  Account account,
  StatementLine l,
) {
  final desc = cleanNarration(l.narration);
  final amount = l.amount.abs();
  final d = qe.parse(
    '$desc ${formatInr(amount, symbol: false).replaceAll(',', '')}',
  );
  d.amount = amount;
  d.date = dateOnly(l.date);
  d.description = desc;
  d.confidence['amount'] = Confidence.high;
  d.confidence['date'] = Confidence.high;
  final incoming = l.amount > 0;
  // "...BILAL BIN NAZAR-IDFCMAYURA": a payment to another of your accounts.
  String compact(String s) =>
      s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
  final nar = compact(l.narration);
  for (final a in book.accounts) {
    if (a.id == account.id || a.archived) continue;
    // "IDFC Mayura CC" is "IDFCMAYURA" in a narration.
    String core(String n) => n.replaceAll(
      RegExp(
        r'\b(cc|credit card|card|bank|wallet|account|savings)\b',
        caseSensitive: false,
      ),
      '',
    );
    final names = [
      for (final n in [a.name, ...a.aliases]) ...[compact(n), compact(core(n))],
    ].where((n) => n.length >= 6);
    if (names.any(nar.contains)) {
      d.type = TxnType.transfer;
      if (incoming) {
        d.accountId = a.id;
      } else {
        d.toAccountId = a.id;
      }
      d.category = null;
      d.entity = null;
      d.confidence['type'] = Confidence.medium;
      break;
    }
  }
  if (d.type == TxnType.transfer) {
    // Keep the other account the reader found; this one is fixed.
    final other = [
      d.accountId,
      d.toAccountId,
    ].where((id) => id != null && id != account.id).firstOrNull;
    if (incoming) {
      d.toAccountId = account.id;
      d.accountId = other;
    } else {
      d.accountId = account.id;
      d.toAccountId = other;
    }
    if (other == null) d.confidence['toAccount'] = Confidence.low;
  } else {
    d.accountId = account.id;
    d.toAccountId = null;
    if (incoming && !d.type.isInflow) {
      d.type = d.partyId != null ? TxnType.gotBack : TxnType.income;
      d.confidence['type'] = Confidence.low;
    } else if (!incoming && !d.type.isOutflow) {
      d.type = TxnType.expense;
      d.confidence['type'] = Confidence.low;
    }
  }
  d.confidence['account'] = Confidence.high;
  return d;
}

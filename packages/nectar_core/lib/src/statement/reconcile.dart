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

  /// One Nectar entry paid as several bank rows (50,000 + 36,042).
  split,

  /// One bank row that is several Nectar entries (a ₹30,000 top-up and its
  /// ₹930 charge, billed as one ₹30,930 row).
  combined,

  /// Many small bank rows and a few Nectar entries that only make sense
  /// together, compared month by month (SIP and other investments).
  group,
}

class Finding {
  Finding(
    this.kind, {
    this.line,
    this.txn,
    this.suggestion,
    this.lines = const [],
    this.txns = const [],
    this.label,
    this.elsewhere,
    this.accountId,
  });
  final FindingKind kind;
  final StatementLine? line;
  final Txn? txn;

  /// For [FindingKind.split] and [FindingKind.group]: the bank rows, and
  /// (for a group) the Nectar entries.
  final List<StatementLine> lines;
  final List<Txn> txns;

  /// "Investments, Oct 2026".
  final String? label;

  /// For [FindingKind.missing]: the same payment already in Nectar, but on
  /// another account. Moving it may be the fix, not adding.
  final Txn? elsewhere;

  /// The account being checked (for group sums).
  final String? accountId;

  /// Bank total of [lines]: paid out (negative) and in.
  Paise get bankOut =>
      lines.where((l) => l.amount < 0).fold(0, (a, l) => a + l.amount);
  Paise get bankIn =>
      lines.where((l) => l.amount > 0).fold(0, (a, l) => a + l.amount);

  /// What [txns] did to the account.
  Paise get nectarTotal =>
      txns.fold(0, (a, t) => a + _effectOn(t, accountId ?? t.accountId));

  /// For [FindingKind.missing]: the entry Nectar would add, filled in from
  /// the narration and your history. You confirm or change it first.
  final Draft? suggestion;

  /// How much this explains of the balance gap (statement − Nectar).
  Paise get effect => switch (kind) {
    FindingKind.missing => line!.amount,
    FindingKind.extra => -_effectOn(txn!, txn!.accountId),
    FindingKind.amountDiffers => line!.amount - _signedFor(txn!, line!),
    FindingKind.matched || FindingKind.split || FindingKind.combined => 0,
    FindingKind.group => bankOut + bankIn - nectarTotal,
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
  final owners = [...book.ownerNames, ?st.holder];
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

  // 0. Investments: dozens of small autopay rows against a few SIP entries.
  //    Compared as one total per month, so you decide once, not 50 times.
  {
    final byMonth = <DateTime, List<StatementLine>>{};
    for (final l in lines) {
      if (isInvestmentRow(l.narration)) {
        (byMonth[DateTime.utc(l.date.year, l.date.month)] ??= []).add(l);
      }
    }
    for (final e in byMonth.entries) {
      final m = e.key;
      final ts = [
        for (final t in txns)
          if (isInvestmentEntry(t) &&
              t.date.year == m.year &&
              t.date.month == m.month)
            t,
      ];
      for (final l in e.value) {
        usedLine.add(l.index);
      }
      for (final t in ts) {
        usedTxn.add(t.id);
      }
      findings.add(
        Finding(
          FindingKind.group,
          lines: e.value,
          txns: ts,
          label: 'Investments, ${_monthName(m)}',
          accountId: accountId,
        ),
      );
    }
  }

  // 1. Same amount, same direction, within a few days. Closest date wins,
  //    then the most shared words.
  for (final l in lines) {
    if (usedLine.contains(l.index)) continue;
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

  // 2. One Nectar entry paid as several bank rows. A note like "paid as
  //    50,000 and 36,042" settles it; otherwise 2 to 4 rows within two
  //    days that add up and look like the entry.
  void split(Txn t, List<StatementLine> parts) {
    usedTxn.add(t.id);
    for (final l in parts) {
      usedLine.add(l.index);
    }
    findings.add(Finding(FindingKind.split, txn: t, lines: parts));
  }

  for (final t in txns) {
    if (usedTxn.contains(t.id)) continue;
    final e = _effectOn(t, accountId);
    final hinted = _amountsIn(t.notes ?? '');
    if (hinted.length < 2 ||
        hinted.fold<Paise>(0, (a, b) => a + b) != e.abs()) {
      continue;
    }
    final parts = <StatementLine>[];
    for (final h in hinted) {
      final l = lines
          .where(
            (l) =>
                !usedLine.contains(l.index) &&
                !parts.contains(l) &&
                l.amount == (e < 0 ? -h : h) &&
                days(t.date, l.date) <= dayWindow,
          )
          .firstOrNull;
      if (l != null) parts.add(l);
    }
    if (parts.length == hinted.length) split(t, parts);
  }

  for (final t in txns) {
    if (usedTxn.contains(t.id)) continue;
    final e = _effectOn(t, accountId);
    final ew = _entryWords(book, t);
    final open = [
      for (final l in lines)
        if (!usedLine.contains(l.index) &&
            (l.amount > 0) == (e > 0) &&
            l.amount.abs() < e.abs() &&
            days(t.date, l.date) <= 2)
          l,
    ]..sort((a, b) => days(a.date, t.date).compareTo(days(b.date, t.date)));
    final pool = open.take(12).toList();
    final found = _subsetSum(pool, e, 4, (parts) {
      final like = [for (final l in parts) _resembles(l.narration, ew)];
      if (!like.contains(true)) return false;
      for (var i = 0; i < parts.length; i++) {
        if (like[i]) continue;
        final wi = _words(parts[i].narration);
        final linked = [
          for (var k = 0; k < parts.length; k++)
            if (k != i && like[k]) k,
        ].any((k) => _words(parts[k].narration).intersection(wi).isNotEmpty);
        if (!linked) return false;
      }
      return true;
    });
    if (found != null) split(t, found);
  }

  // 2b. One bank row that is 2 or 3 Nectar entries within two days (a
  //     top-up and its charge, billed together). At least one entry has
  //     to look like the row, so unrelated amounts don't pair up by luck.
  for (final l in lines) {
    if (usedLine.contains(l.index)) continue;
    final lw = _words(l.narration);
    final pool = [
      for (final t in txns)
        if (!usedTxn.contains(t.id) &&
            days(t.date, l.date) <= 2 &&
            _effectOn(t, accountId) != 0 &&
            (_effectOn(t, accountId) > 0) == (l.amount > 0) &&
            _effectOn(t, accountId).abs() < l.amount.abs())
          t,
    ].take(12).toList();
    List<Txn>? found;
    for (var i = 0; i < pool.length && found == null; i++) {
      for (var j = i + 1; j < pool.length && found == null; j++) {
        final a = _effectOn(pool[i], accountId),
            b = _effectOn(pool[j], accountId);
        if (a + b == l.amount) found = [pool[i], pool[j]];
        for (var k = j + 1; k < pool.length && found == null; k++) {
          if (a + b + _effectOn(pool[k], accountId) == l.amount) {
            found = [pool[i], pool[j], pool[k]];
          }
        }
      }
    }
    if (found == null) continue;
    final like = found.any(
      (t) =>
          _resembles(l.narration, _entryWords(book, t)) ||
          _words(t.description).intersection(lw).isNotEmpty,
    );
    if (!like) continue;
    usedLine.add(l.index);
    for (final t in found) {
      usedTxn.add(t.id);
    }
    findings.add(
      Finding(
        FindingKind.combined,
        line: l,
        lines: [l],
        txns: found,
        accountId: accountId,
      ),
    );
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

  // 4. What's left on the statement is missing from Nectar, unless the
  //    same payment sits on another of your accounts.
  final qe = book.quickEntry(clock: () => to);
  final usedElsewhere = <String>{};
  for (final l in lines) {
    if (usedLine.contains(l.index)) continue;
    Txn? other;
    var otherScore = -1;
    for (final t in book.txns) {
      if (usedElsewhere.contains(t.id) || _effectOn(t, accountId) != 0) {
        continue;
      }
      if (t.amount != l.amount.abs()) continue;
      final d = days(t.date, l.date);
      if (d > dayWindow) continue;
      // Money out of this account would have been money out of the other.
      final dir = _effectOn(t, t.accountId);
      if (dir != 0 && (dir > 0) != (l.amount > 0)) continue;
      final shared = _words(t.description)
          .intersection(_words(l.narration))
          .length;
      // Without a shared word, the same amount is just a coincidence.
      if (shared == 0) continue;
      final score = (dayWindow - d) * 10 + shared;
      if (score > otherScore) {
        otherScore = score;
        other = t;
      }
    }
    if (other != null) usedElsewhere.add(other.id);
    findings.add(
      Finding(
        FindingKind.missing,
        line: l,
        elsewhere: other,
        suggestion: suggestEntry(qe, book, account, l, ownerNames: owners),
      ),
    );
  }

  // 5. What's left in Nectar isn't on the statement.
  for (final t in txns) {
    if (!usedTxn.contains(t.id)) {
      findings.add(Finding(FindingKind.extra, txn: t));
    }
  }

  DateTime when(Finding f) =>
      f.line?.date ?? f.lines.firstOrNull?.date ?? f.txn!.date;
  findings.sort((a, b) => when(a).compareTo(when(b)));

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
  StatementLine l, {
  List<String> ownerNames = const [],
}) {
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
  var named = false;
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
      named = true;
      break;
    }
  }
  String afterName() {
    final i = desc.indexOf(' - ');
    return i < 0 ? '' : desc.substring(i + 3);
  }

  // Your own name in the row: money between your own accounts. The bank
  // code in it (AUBL, IDFB, SBIN...) says which one.
  final mine = [
    for (final n in ownerNames)
      if (compact(n).length >= 6) compact(n),
  ];
  final payee = compact(_counterparty(l.narration));
  final toSelf =
      payee.length >= 6 &&
      mine.any(
        (n) => payee.contains(n) || (payee.length >= 8 && n.contains(payee)),
      );
  if (!named && toSelf) {
    final other = _ownAccountByBankCode(book, account, l.narration);
    d
      ..type = TxnType.transfer
      ..category = null
      ..entity = null
      ..partyId = null
      ..accountId = incoming ? other?.id : account.id
      ..toAccountId = incoming ? account.id : other?.id;
    final what = afterName();
    final label = other == null
        ? (incoming ? 'From my other account' : 'To my other account')
        : (incoming ? 'From ${other.name}' : 'To ${other.name}');
    d.description = what.isEmpty ? label : '$label - $what';
    d.confidence['type'] = Confidence.high;
    named = true;
  }
  // CRED pays a credit card bill: a transfer to one of your cards.
  if (!named &&
      !incoming &&
      RegExp(
        r'\bcred\b|credclub',
        caseSensitive: false,
      ).hasMatch(l.narration)) {
    d
      ..type = TxnType.transfer
      ..category = null
      ..entity = null
      ..partyId = null
      ..accountId = account.id
      ..toAccountId = null
      ..description = 'Card bill via CRED';
    d.confidence['type'] = Confidence.medium;
  }
  // "PAYMENT RECEIVED", "BBPS PAYMENT", "SI Payment Received, Thank You":
  // you paid this card's bill, most likely from the account you usually
  // pay it from.
  if (!named && incoming && account.isCard && isCardPayment(l.narration)) {
    final last = book.txns
        .where(
          (t) =>
              t.type == TxnType.transfer &&
              t.toAccountId == account.id &&
              t.accountId != account.id,
        )
        .fold<Txn?>(
          null,
          (a, t) => a == null || t.date.isAfter(a.date) ? t : a,
        );
    d
      ..type = TxnType.transfer
      ..category = null
      ..entity = null
      ..partyId = null
      ..accountId = last?.accountId
      ..toAccountId = account.id
      ..description = 'Card bill paid';
    d.confidence['type'] = Confidence.high;
    named = true;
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

/// A credit card row that is you paying the bill.
bool isCardPayment(String narration) => RegExp(
  r'payment received|thank you|\bbbps\b|\bpymt\b|autopay|auto debit|'
  r'\bsi payment|payment - thank|neft payment|upi payment received',
  caseSensitive: false,
).hasMatch(narration);

/// Bank codes at the start of an IFSC, and the word your account names use.
const _bankCodes = {
  'AUBL': 'au',
  'IDFB': 'idfc',
  'SBIN': 'sbi',
  'HDFC': 'hdfc',
  'SIBL': 'sib',
  'ICIC': 'icici',
  'UTIB': 'axis',
  'KKBK': 'kotak',
  'INDB': 'indusind',
  'RATN': 'rbl',
  'YESB': 'yes',
  'BARB': 'baroda',
  'CNRB': 'canara',
  'PUNB': 'pnb',
  'FDRL': 'federal',
  'IOBA': 'iob',
  'UBIN': 'union',
  'IDIB': 'indian',
  'ESFB': 'equitas',
  'FINO': 'fino',
  'AIRP': 'airtel',
  'PYTM': 'paytm',
  'JIOP': 'jio',
};

/// Your bank account at the bank named by an IFSC in [narration], when
/// exactly one fits.
Account? _ownAccountByBankCode(
  NectarBook book,
  Account self,
  String narration,
) {
  for (final m in RegExp(
    r'\b([A-Z]{4})0[A-Z0-9]{6}\b',
  ).allMatches(narration.toUpperCase())) {
    final word = _bankCodes[m.group(1)];
    if (word == null) continue;
    final hits = book.accounts.where((a) {
      if (a.id == self.id || a.archived || a.isCard) return false;
      final ws = a.name.toLowerCase().split(RegExp(r'[^a-z0-9]+'));
      return ws.contains(word);
    }).toList();
    if (hits.length == 1) return hits.single;
  }
  return null;
}

final _investRe = RegExp(
  r'clearing corp|iccl|bse clearing|nse clearing|indian clearing|'
  r'mutual ?fund|\bmf\b|zerodha|groww|kuvera|\bcoin\b|camsonline|kfin|'
  r'\bsip\b|smallcase|paytm money|upstox',
  caseSensitive: false,
);

/// A bank row that's an investment order or its refund (SIP autopay,
/// clearing corporations, fund houses).
bool isInvestmentRow(String narration) => _investRe.hasMatch(narration);

/// A Nectar entry that's an investment.
bool isInvestmentEntry(Txn t) =>
    t.category == 'Investment and SIP' ||
    RegExp(
      r'\bsip\b|mutual fund',
      caseSensitive: false,
    ).hasMatch(t.description);

const _monthShort = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];
String _monthName(DateTime m) => '${_monthShort[m.month - 1]} ${m.year}';

/// Amounts written in a note: "Paid as 50,000 and 36,042" -> [50000, 36042].
List<Paise> _amountsIn(String note) => [
  for (final m in RegExp(
    r'(?<![\w.])\d[\d,]*(?:\.\d{1,2})?(?:k|l)?(?![\w])',
    caseSensitive: false,
  ).allMatches(note))
    ?parseAmountToken(m[0]!),
].where((a) => a >= 10000).toList();

/// Words that describe an entry: its description, notes and party.
Set<String> _entryWords(NectarBook book, Txn t) => {
  ..._words(t.description),
  ..._words(t.notes ?? ''),
  ..._words(
    book.parties.where((p) => p.id == t.partyId).firstOrNull?.name ?? '',
  ),
};

/// A bank row looks like the entry: a shared word, or an entry word glued
/// inside the narration ("REPAYMENTSREELEKHM").
bool _resembles(String narration, Set<String> entryWords) {
  final nw = _words(narration);
  if (nw.intersection(entryWords).isNotEmpty) return true;
  final glued = narration.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');
  return entryWords.any((w) => w.length >= 5 && glued.contains(w));
}

/// 2 to [maxParts] rows from [pool] adding up to [target] that [ok] accepts.
List<StatementLine>? _subsetSum(
  List<StatementLine> pool,
  Paise target,
  int maxParts,
  bool Function(List<StatementLine>) ok,
) {
  List<StatementLine>? found;
  void go(int from, List<StatementLine> picked, Paise sum) {
    if (found != null) return;
    if (picked.length >= 2 && sum == target) {
      if (ok(picked)) found = [...picked];
      return;
    }
    if (picked.length == maxParts) return;
    for (var i = from; i < pool.length && found == null; i++) {
      final next = sum + pool[i].amount;
      // Same sign as the target: never overshoot.
      if (target < 0 ? next < target : next > target) continue;
      go(i + 1, [...picked, pool[i]], next);
    }
  }

  go(0, [], 0);
  return found;
}

/// Who the money went to or came from: the first real part of a narration
/// ("UPI-MRBILAL BIN NAZAR-98475...@AXL-..." -> "MRBILAL BIN NAZAR").
String _counterparty(String narration) {
  const prefixes = {
    'upi', 'imps', 'neft', 'rtgs', 'ft', 'mb', 'autopay', 'neft dr', //
    'neft cr', 'rtgs dr', 'rtgs cr', 'ach d', 'ach c', 'ib', 'pos',
  };
  for (final raw in narration.split('-')) {
    final p = raw.trim();
    final low = p.toLowerCase();
    if (p.isEmpty || prefixes.contains(low)) continue;
    final letters = p.replaceAll(RegExp(r'[^A-Za-z]'), '').length;
    if (letters < 3 || p.contains('@') || p.contains('*')) continue;
    if (RegExp(r'\d{4,}').hasMatch(p) && letters < p.length / 2) continue;
    return p;
  }
  return '';
}

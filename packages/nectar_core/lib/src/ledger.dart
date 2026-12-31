import 'model.dart';
import 'money.dart';

/// Balances, dues and monthly totals, always calculated from transactions.
///
/// The rules match the Personal Finance sheet's formulas exactly, so the
/// numbers agree with the sheet while both are in use.
class Ledger {
  Ledger({
    required List<Account> accounts,
    required List<Txn> txns,
    List<Party> parties = const [],
    required DateTime startDate,
    this.monthlyLimit,
  }) : accounts = List.unmodifiable(accounts),
       parties = List.unmodifiable(parties),
       startDate = dateOnly(startDate),
       txns = List.unmodifiable(
         txns.where((t) => !dateOnly(t.date).isBefore(dateOnly(startDate))),
       );

  final List<Account> accounts;
  final List<Party> parties;

  /// Only transactions on or after [startDate] count, as in the sheet.
  final List<Txn> txns;
  final DateTime startDate;
  final Paise? monthlyLimit;

  Account account(String id) => accounts.firstWhere((a) => a.id == id);

  /// Income, refunds, got-back and borrowed into the account, plus transfers
  /// arriving in it.
  Paise moneyIn(String accountId, {DateTime? upTo}) {
    var sum = 0;
    for (final t in _upTo(upTo)) {
      if (t.accountId == accountId && t.type.isInflow) sum += t.amount;
      if (t.type == TxnType.transfer && t.toAccountId == accountId) {
        sum += t.amount;
      }
    }
    return sum;
  }

  /// Expenses, lent, repaid and transfers leaving the account.
  Paise moneyOut(String accountId, {DateTime? upTo}) {
    var sum = 0;
    for (final t in _upTo(upTo)) {
      if (t.accountId == accountId && t.type.isOutflow) sum += t.amount;
    }
    return sum;
  }

  /// Banks, wallets and cash: money held. Cards: a negative number means
  /// you owe that much (same sign convention as the sheet).
  Paise balance(String accountId, {DateTime? upTo}) {
    final a = account(accountId);
    final inn = moneyIn(accountId, upTo: upTo);
    final out = moneyOut(accountId, upTo: upTo);
    if (a.isCard) return -(a.openingBalance - inn + out);
    return a.openingBalance + inn - out;
  }

  /// Amount owed on a card (positive = you owe).
  Paise cardOwed(String cardId, {DateTime? upTo}) =>
      -balance(cardId, upTo: upTo);

  Paise get moneyHeld =>
      accounts.where((a) => !a.isCard).fold(0, (s, a) => s + balance(a.id));

  Paise get cardOutstanding =>
      -accounts.where((a) => a.isCard).fold(0, (s, a) => s + balance(a.id));

  /// What the card should owe on its statement date, from your entries.
  /// Compare with the bank's statement total to spot missing entries.
  Paise trackedStatementDue(String cardId, DateTime statementDate) =>
      cardOwed(cardId, upTo: statementDate);

  /// Spending on the card between two dates (inclusive).
  Paise cycleSpends(String cardId, DateTime from, DateTime to) {
    final f = dateOnly(from), e = dateOnly(to);
    var sum = 0;
    for (final t in txns) {
      final d = dateOnly(t.date);
      if (d.isBefore(f) || d.isAfter(e)) continue;
      if (t.accountId == cardId && t.type.isOutflow) sum += t.amount;
    }
    return sum;
  }

  /// Statement check: positive = statement has more than you logged.
  StatementCheck checkStatement(
    String cardId,
    DateTime statementDate,
    Paise statementTotal,
  ) {
    final tracked = trackedStatementDue(cardId, statementDate);
    return StatementCheck(statementTotal, tracked);
  }

  DueBalance due(String partyId) {
    final p = parties.firstWhere((x) => x.id == partyId);
    var lent = 0, reimbursable = 0, gotBack = 0, borrowed = 0, repaid = 0;
    for (final t in txns) {
      final isParty = t.partyId == p.id;
      if (isParty && t.type == TxnType.lent) lent += t.amount;
      if (isParty && t.type == TxnType.gotBack) gotBack += t.amount;
      if (isParty && t.type == TxnType.borrowed) borrowed += t.amount;
      if (isParty && t.type == TxnType.repaid) repaid += t.amount;
      if (t.type == TxnType.expense && t.claim.isClaimable) {
        // Claimable expenses tagged to this party, or to an entity of the
        // same name when no party is set (e.g. entity "CAX").
        final entityMatch =
            t.partyId == null &&
            t.entity != null &&
            normalizeName(t.entity!) == normalizeName(p.name);
        if (isParty || entityMatch) reimbursable += t.amount;
      }
      if (isParty && t.type == TxnType.transfer && p.linkedAccountId != null) {
        if (t.accountId == p.linkedAccountId) borrowed += t.amount;
        if (t.toAccountId == p.linkedAccountId) repaid += t.amount;
      }
    }
    return DueBalance(
      party: p,
      lent: lent,
      reimbursable: reimbursable,
      gotBack: gotBack,
      borrowed: borrowed,
      repaid: repaid,
    );
  }

  /// Every entry that changes what [partyId] and you owe each other, oldest
  /// first, with the balance after each (positive: they owe you). Adds up
  /// to [due].
  List<DueLine> dueLines(String partyId) {
    final p = parties.firstWhere((x) => x.id == partyId);
    final hits = <(int, Txn, Paise)>[];
    for (var i = 0; i < txns.length; i++) {
      final change = _dueChange(p, txns[i]);
      if (change != 0) hits.add((i, txns[i], change));
    }
    hits.sort((a, b) {
      final d = a.$2.date.compareTo(b.$2.date);
      return d != 0 ? d : a.$1.compareTo(b.$1);
    });
    var balance = p.openingTheyOwe - p.openingIOwe;
    return [
      for (final (_, t, change) in hits) DueLine(t, change, balance += change),
    ];
  }

  /// How much [t] adds to what [p] owes you (negative: to what you owe).
  /// The same rules as [due].
  static Paise _dueChange(Party p, Txn t) {
    final isParty = t.partyId == p.id;
    switch (t.type) {
      case TxnType.lent when isParty:
        return t.amount;
      case TxnType.gotBack when isParty:
        return -t.amount;
      case TxnType.borrowed when isParty:
        return -t.amount;
      case TxnType.repaid when isParty:
        return t.amount;
      case TxnType.expense when t.claim.isClaimable:
        final entityMatch =
            t.partyId == null &&
            t.entity != null &&
            normalizeName(t.entity!) == normalizeName(p.name);
        return isParty || entityMatch ? t.amount : 0;
      case TxnType.transfer when isParty && p.linkedAccountId != null:
        var c = 0;
        if (t.accountId == p.linkedAccountId) c -= t.amount;
        if (t.toAccountId == p.linkedAccountId) c += t.amount;
        return c;
      default:
        return 0;
    }
  }

  Paise get othersOweMe => parties
      .map((p) => due(p.id).net)
      .where((n) => n > 0)
      .fold(0, (s, n) => s + n);

  Paise get iOweOthers => -parties
      .map((p) => due(p.id).net)
      .where((n) => n < 0)
      .fold(0, (s, n) => s + n);

  MonthSummary month(int year, int month) {
    final from = DateTime.utc(year, month);
    final to = DateTime.utc(year, month + 1);
    final inMonth = txns.where((t) {
      final d = dateOnly(t.date);
      return !d.isBefore(from) && d.isBefore(to);
    });
    var income = 0, personal = 0, invested = 0;
    final byEntity = <String, Paise>{};
    for (final t in inMonth) {
      final isPersonal =
          t.entity == null ||
          t.entity!.trim().isEmpty ||
          normalizeName(t.entity!) == 'personal';
      final isSip = t.category == 'Investment and SIP';
      if (t.type == TxnType.income) income += t.amount;
      if (t.type == TxnType.expense) {
        if (isSip) invested += t.amount;
        if (isPersonal && !isSip) personal += t.amount;
        if (!isPersonal) {
          // The part of a company bill you don't claim back is yours.
          final mine = isSip ? 0 : t.unclaimed;
          personal += mine;
          byEntity.update(
            t.entity!,
            (v) => v + t.amount - mine,
            ifAbsent: () => t.amount - mine,
          );
        }
      }
      if (t.type == TxnType.refund && isPersonal && !isSip) {
        personal -= t.amount;
      }
      if (t.type == TxnType.repaid && t.category == 'EMI and Loan') {
        personal += t.amount;
      }
    }
    return MonthSummary(
      income: income,
      personalSpend: personal,
      invested: invested,
      entitySpend: byEntity,
      limit: monthlyLimit,
    );
  }

  Iterable<Txn> _upTo(DateTime? upTo) {
    if (upTo == null) return txns;
    final e = dateOnly(upTo);
    return txns.where((t) => !dateOnly(t.date).isAfter(e));
  }
}

/// One entry in a person's dues history.
class DueLine {
  DueLine(this.txn, this.change, this.balance);
  final Txn txn;

  /// Added to what they owe you (negative: to what you owe them).
  final Paise change;

  /// After this entry. Positive: they owe you.
  final Paise balance;
}

class DueBalance {
  DueBalance({
    required this.party,
    required this.lent,
    required this.reimbursable,
    required this.gotBack,
    required this.borrowed,
    required this.repaid,
  });

  final Party party;
  final Paise lent, reimbursable, gotBack, borrowed, repaid;

  /// Positive: they owe you. Negative: you owe them.
  Paise get net =>
      (party.openingTheyOwe + lent + reimbursable - gotBack) -
      (party.openingIOwe + borrowed - repaid);

  String get status =>
      net.abs() < 100 ? 'Settled' : (net > 0 ? 'They Owe Me' : 'I Owe');
}

class StatementCheck {
  StatementCheck(this.statementTotal, this.tracked);
  final Paise statementTotal;
  final Paise tracked;
  Paise get difference => statementTotal - tracked;

  String get status => difference.abs() < 100
      ? 'Matches'
      : (difference > 0 ? 'Missing Entries' : 'Extra Entries');
}

class MonthSummary {
  MonthSummary({
    required this.income,
    required this.personalSpend,
    required this.invested,
    required this.entitySpend,
    this.limit,
  });

  final Paise income;

  /// Personal expenses (not SIP), less personal refunds, plus EMI repayments.
  final Paise personalSpend;
  final Paise invested;

  /// Spending tagged to CAX, C4B and so on.
  final Map<String, Paise> entitySpend;
  final Paise? limit;
  Paise? get remaining => limit == null ? null : limit! - personalSpend;
}

import 'model.dart';

/// A problem that keeps an entry in Needs review instead of the ledger.
class Issue {
  const Issue(this.field, this.message);
  final String field;
  final String message;

  @override
  String toString() => '$field: $message';
}

/// Raw values for one entry, as they arrive from a sheet row or a draft,
/// before names are resolved to ids.
class RawEntry {
  RawEntry({
    this.date,
    this.type,
    this.amount,
    this.account,
    this.toAccount,
    this.description,
    this.category,
    this.entity,
    this.claim,
    this.party,
    this.notes,
    this.ref,
  });

  final DateTime? date;
  final String? type;
  final num? amount;
  final String? account;
  final String? toAccount;
  final String? description;
  final String? category;
  final String? entity;
  final String? claim;
  final String? party;
  final String? notes;

  /// Where it came from, e.g. "Log!255".
  final String? ref;
}

/// Checks an entry against the known accounts, parties and categories.
/// Returns an empty list when it is safe to import.
List<Issue> validateEntry(
  RawEntry e, {
  required List<Account> accounts,
  List<Party> parties = const [],
  List<String> categories = const [],
}) {
  final issues = <Issue>[];
  bool blank(String? s) => s == null || s.trim().isEmpty;
  Account? findAccount(String name) {
    for (final a in accounts) {
      if (a.answersTo(name)) return a;
    }
    return null;
  }

  if (e.date == null) issues.add(const Issue('date', 'Missing date'));
  if (e.amount == null) {
    issues.add(const Issue('amount', 'Missing amount'));
  } else if (e.amount! <= 0) {
    issues.add(const Issue('amount', 'Amount must be more than zero'));
  }

  final type = TxnType.fromLabel(e.type);
  if (blank(e.type)) {
    issues.add(const Issue('type', 'Missing type'));
  } else if (type == null) {
    issues.add(Issue('type', 'Unknown type "${e.type}"'));
  }

  if (blank(e.account)) {
    issues.add(const Issue('account', 'Missing account'));
  } else if (findAccount(e.account!) == null) {
    issues.add(Issue('account', 'Unknown account "${e.account!.trim()}"'));
  }

  if (type == TxnType.transfer) {
    if (blank(e.toAccount)) {
      issues.add(const Issue('toAccount', 'A transfer needs a "to" account'));
    } else if (findAccount(e.toAccount!) == null) {
      issues.add(
        Issue('toAccount', 'Unknown account "${e.toAccount!.trim()}"'),
      );
    } else if (!blank(e.account) &&
        findAccount(e.account!) == findAccount(e.toAccount!)) {
      issues.add(const Issue('toAccount', 'From and to are the same account'));
    }
  }

  if (type != null && type.needsParty && blank(e.party)) {
    issues.add(Issue('party', '${type.label} needs a person or party'));
  }
  if (!blank(e.party) &&
      parties.isNotEmpty &&
      !parties.any((p) => normalizeName(p.name) == normalizeName(e.party!))) {
    issues.add(Issue('party', 'Unknown party "${e.party!.trim()}"'));
  }

  if (!blank(e.category) &&
      categories.isNotEmpty &&
      !categories.any((c) => normalizeName(c) == normalizeName(e.category!))) {
    issues.add(Issue('category', 'Unknown category "${e.category!.trim()}"'));
  }
  return issues;
}

// Reads a business sentence such as "Paid Mahesh 10000 for IBM from HDFC"
// or "Received 1.4L from CAX for HCL into Antcep" into a draft you confirm.
import '../money.dart';
import 'link.dart' show MovementKind;
import 'model.dart';

class BizDraft {
  BizDraft({required this.text, required this.date});
  final String text;
  DateTime date;
  MovementKind kind = MovementKind.expense;
  Paise? amount;
  String? projectId;
  String? vendorId;
  String? lineId;

  /// Account the money left (payment, expense, transfer) or arrived in
  /// (receipt, the other end of a transfer).
  String? accountId;
  String? toAccountId;
  String item = '';

  /// What still needs filling before it can be saved.
  List<String> get missing => [
    if (amount == null) 'amount',
    if (projectId == null && kind != MovementKind.transfer) 'project',
    if (kind == MovementKind.vendorPayment && vendorId == null) 'vendor',
    if (accountId == null) 'account',
    if (kind == MovementKind.transfer && toAccountId == null) 'to account',
  ];
}

final _tokenRe = RegExp(r"[\w.,₹'-]+");
const _filler = {
  'paid', 'pay', 'paying', 'to', 'for', 'from', 'into', 'in', 'on', 'via', //
  'received', 'receive', 'got', 'the', 'a', 'an', 'of', 'and', 'with',
  'transfer', 'transferred', 'moved', 'sent', 'forwarded', 'expense',
  'spent', 'rs', 'inr', 'today', 'yesterday', 'advance', 'payment',
};

const _monthWords = {
  'jan', 'feb', 'mar', 'apr', 'may', 'jun', 'jul', 'aug', 'sep', 'sept', //
  'oct', 'nov', 'dec', 'january', 'february', 'march', 'april', 'june',
  'july', 'august', 'september', 'october', 'november', 'december',
  'monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday',
  'sunday', 'mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun',
};

Set<String> _words(String s) => {
  for (final m in RegExp(r'[a-z0-9]{3,}').allMatches(s.toLowerCase())) m[0]!,
};

/// Reads [text] against the business records. [date] comes from the
/// personal quick entry's date reading ("yesterday", "23 nov").
BizDraft parseBizEntry(String text, BusinessBook b, {required DateTime date}) {
  final d = BizDraft(text: text, date: date);
  final lower = text.toLowerCase();
  final tokens = [for (final m in _tokenRe.allMatches(lower)) m[0]!];
  final used = List<bool>.filled(tokens.length, false);

  // Amount: the first amount-looking token.
  for (var i = 0; i < tokens.length; i++) {
    if (RegExp(r'^\d{1,2}(st|nd|rd|th)?$').hasMatch(tokens[i]) &&
        i + 1 < tokens.length &&
        RegExp(r'^[a-z]{3,9}$').hasMatch(tokens[i + 1])) {
      continue; // "23 nov" is a date
    }
    final a = parseAmountToken(tokens[i]);
    if (a != null && a > 0) {
      d.amount = a;
      used[i] = true;
      break;
    }
  }

  // Kind.
  if (RegExp(r'\b(received|receive|got|client paid|came in)\b')
      .hasMatch(lower)) {
    d.kind = MovementKind.receipt;
  } else if (RegExp(r'\b(transfer|transferred|moved|forwarded|sent)\b')
      .hasMatch(lower)) {
    d.kind = MovementKind.transfer;
  }

  // Project: its code ("IBM-007", "ibm"), else words of its name.
  Project? project;
  for (final p in b.projects) {
    final code = p.code.toLowerCase();
    final prefix = code.split(RegExp(r'[-\s]')).first;
    for (var i = 0; i < tokens.length; i++) {
      if (tokens[i] == code || (prefix.length >= 3 && tokens[i] == prefix)) {
        project = p;
        used[i] = true;
      }
    }
    if (project != null) break;
  }
  if (project == null) {
    var best = 0;
    for (final p in b.projects) {
      final n = _words(p.name).difference(_filler).length;
      if (n == 0) continue;
      final hits = _words(p.name).intersection(_words(lower)).length;
      if (hits > best) {
        best = hits;
        project = p;
      }
    }
  }
  d.projectId = project?.id;

  // Vendor.
  Vendor? vendor;
  for (final v in b.vendors) {
    final vw = _words(v.name);
    for (var i = 0; i < tokens.length; i++) {
      if (vw.contains(tokens[i].replaceAll(RegExp(r'[^a-z0-9]'), ''))) {
        vendor = v;
        used[i] = true;
      }
    }
    if (vendor != null) break;
  }
  if (vendor != null) {
    d.vendorId = vendor.id;
    if (d.kind == MovementKind.expense) d.kind = MovementKind.vendorPayment;
    // Their line on this project; the only approved one, if just one.
    final lines = b.lines
        .where(
          (l) =>
              l.vendorId == vendor!.id &&
              (project == null || l.projectId == project.id),
        )
        .toList();
    final approved = lines
        .where((l) => l.status == LineStatus.approved)
        .toList();
    final byWord = lines.where(
      (l) => _words(l.item).intersection(_words(lower)).isNotEmpty,
    );
    final line = byWord.length == 1
        ? byWord.single
        : approved.length == 1
        ? approved.single
        : null;
    d.lineId = line?.id;
    if (project == null && line != null) d.projectId = line.projectId;
  }

  // Accounts: the word after from / into / to, else any account word.
  BizAccount? accountAfter(Set<String> markers) {
    for (var i = 0; i < tokens.length - 1; i++) {
      if (!markers.contains(tokens[i])) continue;
      for (var j = i + 1; j < tokens.length && j <= i + 3; j++) {
        final t = tokens[j];
        final hit = b.accounts.where((a) {
          final aw = _words('${a.name} ${a.bank ?? ''} ${a.holder ?? ''}');
          return aw.contains(t) && !_filler.contains(t);
        }).toList();
        if (hit.isNotEmpty) {
          used[j] = true;
          // "card" prefers a card, otherwise the first.
          return hit.length == 1
              ? hit.single
              : hit.firstWhere(
                  (a) =>
                      lower.contains('card') ==
                      a.name.toLowerCase().contains('card'),
                  orElse: () => hit.first,
                );
        }
      }
    }
    return null;
  }

  final from = accountAfter({'from'});
  final into = accountAfter({'into', 'in', 'to'});
  switch (d.kind) {
    case MovementKind.receipt:
      d.accountId = (into ?? from)?.id;
    case MovementKind.transfer:
      d.accountId = from?.id;
      d.toAccountId = into?.id;
    case MovementKind.vendorPayment || MovementKind.expense:
      d.accountId = from?.id;
  }

  // What's left is the description.
  final rest = <String>[];
  for (var i = 0; i < tokens.length; i++) {
    if (used[i] || _filler.contains(tokens[i])) continue;
    if (RegExp(r'^\d+(st|nd|rd|th)?$|^\d+[/-]\d+').hasMatch(tokens[i]) ||
        _monthWords.contains(tokens[i])) {
      continue;
    }
    if (project != null && _words(project.name).contains(tokens[i])) {
      continue;
    }
    if (b.accounts.any(
      (a) => _words('${a.name} ${a.bank ?? ''}').contains(tokens[i]),
    )) {
      continue;
    }
    rest.add(tokens[i]);
  }
  d.item = rest.join(' ');
  return d;
}

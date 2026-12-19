// Search that understands what you meant.
//
// "hostingr nov" finds the Hostinger entries in November; "food 2 dec"
// finds lunch on 2 December even though no entry says "food"; "10k mahesh"
// finds ₹10,000 paid to Mahesh. Letter-for-letter matches always come
// first; close spellings, related words and categories come after, each
// with the reason it was shown.
import 'book.dart';
import 'business/effective.dart';
import 'model.dart';
import 'money.dart';

/// Something the search understood as a filter, shown as a chip.
class Understood {
  Understood(this.label, this.text);

  /// "November 2026", "₹10,000", "Lent".
  final String label;

  /// The words in the query it came from (removed when the chip is closed).
  final String text;
}

class ParsedQuery {
  ParsedQuery(this.raw);
  final String raw;
  final List<String> terms = [];
  final List<String> phrases = [];
  final List<Understood> understood = [];
  DateTime? from, to; // inclusive dates
  Paise? min, max;
  final Set<TxnType> types = {};
  bool claimOnly = false;
  bool businessOnly = false;

  bool get isEmpty =>
      terms.isEmpty &&
      phrases.isEmpty &&
      from == null &&
      min == null &&
      max == null &&
      types.isEmpty &&
      !claimOnly &&
      !businessOnly;
}

const _months = {
  'jan': 1,
  'january': 1,
  'feb': 2,
  'february': 2,
  'mar': 3,
  'march': 3,
  'apr': 4,
  'april': 4,
  'may': 5,
  'jun': 6,
  'june': 6,
  'jul': 7,
  'july': 7,
  'aug': 8,
  'august': 8,
  'sep': 9,
  'sept': 9,
  'september': 9,
  'oct': 10,
  'october': 10,
  'nov': 11,
  'november': 11,
  'dec': 12,
  'december': 12,
};
const _monthNames = [
  '',
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

/// Words that don't help find anything.
const _stop = {
  'a',
  'an',
  'the',
  'for',
  'from',
  'to',
  'of',
  'on',
  'in',
  'at',
  'by',
  'with',
  'and',
  'my',
  'me',
  'i',
  'paid',
  'pay',
  'spent',
  'spend',
  'bought',
  'entry',
  'entries',
  'payment',
  'payments',
  'show',
  'find',
  'all',
  'rs',
  'inr',
  'rupees',
  'was',
  'that',
  'this',
  'what',
  'did',
};

/// General words and what they cover: "food" finds lunch and Swiggy,
/// "cab" finds Uber. A specific word ("hostinger") finds only itself.
const _related = <(List<String>, List<String>)>[
  (
    ['food', 'meal', 'meals', 'eat', 'eating', 'eatout'],
    [
      'lunch',
      'dinner',
      'breakfast',
      'snack',
      'snacks',
      'swiggy',
      'zomato',
      'restaurant',
      'cafe',
      'coffee',
      'tea',
      'biryani',
    ],
  ),
  (
    ['cab', 'cabs', 'taxi', 'ride', 'rides', 'commute'],
    ['uber', 'ola', 'rapido', 'auto', 'driver'],
  ),
  (
    ['travel', 'trip', 'trips'],
    ['flight', 'train', 'bus', 'hotel', 'uber', 'ola', 'rapido', 'cab'],
  ),
  (['fuel'], ['petrol', 'diesel', 'charging', 'ev']),
  (
    ['grocery', 'groceries'],
    [
      'bigbasket',
      'blinkit',
      'zepto',
      'instamart',
      'dmart',
      'vegetables',
      'supermarket',
    ],
  ),
  (
    ['server', 'servers', 'hosting', 'cloud'],
    ['hostinger', 'aws', 'digitalocean', 'droplet', 'vps', 'domain'],
  ),
  (['phone', 'mobile', 'recharge'], ['jio', 'airtel', 'vi', 'recharge']),
  (['internet', 'wifi', 'broadband'], ['act', 'fiber', 'airtel', 'jio']),
  (['medical', 'health'], ['medicine', 'pharmacy', 'doctor', 'hospital']),
  (['shopping'], ['amazon', 'flipkart', 'myntra', 'meesho', 'ajio']),
  (
    ['subscription', 'subscriptions'],
    ['netflix', 'spotify', 'prime', 'youtube', 'hotstar', 'chatgpt', 'claude'],
  ),
  (['ai'], ['gemini', 'openai', 'chatgpt', 'claude', 'anthropic']),
  (
    ['invest', 'investment', 'investments'],
    ['sip', 'mutual', 'fund', 'stocks', 'zerodha', 'groww'],
  ),
  (['loan', 'loans'], ['lent', 'lending', 'borrowed', 'advance']),
];

String _fold(String s) => s
    .toLowerCase()
    .replaceAll(RegExp(r"[’'`]"), '')
    .replaceAll(RegExp(r'[^a-z0-9.₹]+'), ' ')
    .trim();

List<String> _words(String s) => [
  for (final w in _fold(s).split(' '))
    if (w.isNotEmpty) w.replaceAll(RegExp(r'^\.+|\.+$'), ''),
];

/// Edits to turn [a] into [b] (letters swapped count as one).
int editDistance(String a, String b, [int limit = 3]) {
  if ((a.length - b.length).abs() > limit) return limit + 1;
  final d = List.generate(a.length + 1, (_) => List.filled(b.length + 1, 0));
  for (var i = 0; i <= a.length; i++) {
    d[i][0] = i;
  }
  for (var j = 0; j <= b.length; j++) {
    d[0][j] = j;
  }
  for (var i = 1; i <= a.length; i++) {
    var best = limit + 1;
    for (var j = 1; j <= b.length; j++) {
      final cost = a[i - 1] == b[j - 1] ? 0 : 1;
      var v = [
        d[i - 1][j] + 1,
        d[i][j - 1] + 1,
        d[i - 1][j - 1] + cost,
      ].reduce((x, y) => x < y ? x : y);
      if (i > 1 && j > 1 && a[i - 1] == b[j - 2] && a[i - 2] == b[j - 1]) {
        v = v < d[i - 2][j - 2] + 1 ? v : d[i - 2][j - 2] + 1;
      }
      d[i][j] = v;
      if (v < best) best = v;
    }
    if (best > limit) return limit + 1;
  }
  return d[a.length][b.length];
}

Paise? _amount(String w) {
  final m = RegExp(r'^₹?(\d+(?:\.\d+)?)(k|l|lakh|lac|cr)?$').firstMatch(w);
  if (m == null) return null;
  final n = double.parse(m[1]!);
  final mult = switch (m[2]) {
    'k' => 1000,
    'l' || 'lakh' || 'lac' => 100000,
    'cr' => 10000000,
    _ => 1,
  };
  return (n * mult * 100).round();
}

ParsedQuery parseQuery(String raw, {required DateTime today}) {
  final q = ParsedQuery(raw);
  var text = raw;
  // "exact phrases" in quotes.
  for (final m in RegExp(r'"([^"]+)"').allMatches(raw)) {
    q.phrases.add(_fold(m[1]!));
    q.understood.add(Understood('"${m[1]}"', m[0]!));
  }
  text = text.replaceAll(RegExp(r'"[^"]*"'), ' ');
  final words = text
      .toLowerCase()
      .replaceAll(',', '')
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .toList();
  DateTime day(int y, int m, int d) => DateTime.utc(y, m, d);
  final t0 = day(today.year, today.month, today.day);

  void setDates(DateTime a, DateTime b, String label, String src) {
    q.from = a;
    q.to = b;
    q.understood.add(Understood(label, src));
  }

  for (var i = 0; i < words.length; i++) {
    final w = words[i];
    final next = i + 1 < words.length ? words[i + 1] : null;
    String two() => '$w $next';

    // Amount ranges: "over 5k", "under 500", "500-1000".
    if ({'over', 'above', 'more', '>'}.contains(w) && next != null) {
      final a = _amount(
        next == 'than' && i + 2 < words.length ? words[i + 2] : next,
      );
      if (a != null) {
        q.min = a + 1;
        final n = next == 'than' ? 2 : 1;
        q.understood.add(
          Understood(
            'Over ${formatInr(a)}',
            words.sublist(i, i + n + 1).join(' '),
          ),
        );
        i += n;
        continue;
      }
    }
    if ({'under', 'below', 'less', '<'}.contains(w) && next != null) {
      final a = _amount(
        next == 'than' && i + 2 < words.length ? words[i + 2] : next,
      );
      if (a != null) {
        q.max = a - 1;
        final n = next == 'than' ? 2 : 1;
        q.understood.add(
          Understood(
            'Under ${formatInr(a)}',
            words.sublist(i, i + n + 1).join(' '),
          ),
        );
        i += n;
        continue;
      }
    }
    final range = RegExp(r'^(₹?[\d.]+[kl]?)-(₹?[\d.]+[kl]?)$').firstMatch(w);
    if (range != null) {
      final a = _amount(range[1]!), b = _amount(range[2]!);
      if (a != null && b != null) {
        q.min = a;
        q.max = b;
        q.understood.add(Understood('${formatInr(a)} to ${formatInr(b)}', w));
        continue;
      }
    }
    // Words about time.
    if (w == 'today') {
      setDates(t0, t0, 'Today', w);
      continue;
    }
    if (w == 'yesterday') {
      final y = t0.subtract(const Duration(days: 1));
      setDates(y, y, 'Yesterday', w);
      continue;
    }
    if ((w == 'this' || w == 'last') &&
        {'week', 'month', 'year'}.contains(next)) {
      final last = w == 'last';
      switch (next) {
        case 'week':
          final start = t0.subtract(
            Duration(days: t0.weekday - 1 + (last ? 7 : 0)),
          );
          setDates(
            start,
            start.add(const Duration(days: 6)),
            last ? 'Last week' : 'This week',
            two(),
          );
        case 'month':
          final m = DateTime.utc(t0.year, t0.month - (last ? 1 : 0));
          setDates(m, DateTime.utc(m.year, m.month + 1, 0), _label(m), two());
        case 'year':
          final y = t0.year - (last ? 1 : 0);
          setDates(day(y, 1, 1), day(y, 12, 31), '$y', two());
      }
      i++;
      continue;
    }
    // "2 dec", "dec 2", "nov", "nov 2026", "2026-12-02", "2/12".
    final iso = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})$').firstMatch(w);
    if (iso != null) {
      final d = day(int.parse(iso[1]!), int.parse(iso[2]!), int.parse(iso[3]!));
      setDates(d, d, _dayLabel(d), w);
      continue;
    }
    final slash = RegExp(r'^(\d{1,2})/(\d{1,2})(?:/(\d{2,4}))?$').firstMatch(w);
    if (slash != null) {
      var y = slash[3] == null ? today.year : int.parse(slash[3]!);
      if (y < 100) y += 2000;
      final m = int.parse(slash[2]!), dd = int.parse(slash[1]!);
      if (m >= 1 && m <= 12 && dd >= 1 && dd <= 31) {
        final d = day(y, m, dd);
        setDates(d, d, _dayLabel(d), w);
        continue;
      }
    }
    final mo = _months[w];
    if (mo != null) {
      final prevDay = i > 0 ? int.tryParse(words[i - 1]) : null;
      final nextNum = next == null ? null : int.tryParse(next);
      final y0 = mo > today.month ? today.year - 1 : today.year;
      if (nextNum != null && nextNum > 31) {
        final m = day(nextNum, mo, 1);
        setDates(m, DateTime.utc(nextNum, mo + 1, 0), _label(m), two());
        i++;
        continue;
      }
      if (nextNum != null && nextNum >= 1 && nextNum <= 31) {
        final d = day(y0, mo, nextNum);
        setDates(d, d, _dayLabel(d), two());
        i++;
        continue;
      }
      if (prevDay != null &&
          prevDay >= 1 &&
          prevDay <= 31 &&
          q.terms.isNotEmpty &&
          q.terms.last == words[i - 1]) {
        q.terms.removeLast();
        final d = day(y0, mo, prevDay);
        setDates(d, d, _dayLabel(d), '${words[i - 1]} $w');
        continue;
      }
      final m = day(y0, mo, 1);
      setDates(m, DateTime.utc(y0, mo + 1, 0), _label(m), w);
      continue;
    }
    // Kinds of entry.
    final type = switch (w) {
      'lent' || 'lend' || 'loaned' => TxnType.lent,
      'borrowed' || 'borrow' => TxnType.borrowed,
      'income' || 'received' || 'credited' => TxnType.income,
      'transfer' || 'transfers' || 'moved' => TxnType.transfer,
      _ => null,
    };
    if (type != null) {
      q.types.add(type);
      q.understood.add(Understood(type.label, w));
      continue;
    }
    if (w == 'claim' || w == 'reimbursable' || w == 'unclaimed') {
      q.claimOnly = true;
      q.understood.add(Understood('To claim', w));
      continue;
    }
    if (w == 'business' || w == 'tagged') {
      q.businessOnly = true;
      q.understood.add(Understood('Business', w));
      continue;
    }
    if (_stop.contains(w)) continue;
    // A plain amount: "10k", "₹2,000", "5000". A small number could be a
    // day or part of a name, so it's also kept as a word.
    final a = _amount(w);
    if (a != null && RegExp(r'[k₹l]|\d{3,}').hasMatch(w)) {
      q.min = a;
      q.max = a;
      q.understood.add(Understood(formatInr(a), w));
      continue;
    }
    for (final part in _words(w)) {
      if (!_stop.contains(part)) q.terms.add(part);
    }
  }
  return q;
}

String _label(DateTime m) => '${_monthNames[m.month]} ${m.year}';
String _dayLabel(DateTime d) =>
    '${d.day} ${_monthNames[d.month].substring(0, 3)} ${d.year}';

// ------------------------------------------------------------- matching

/// How well one word of the query matched, and why.
class _Match {
  const _Match(this.score, this.exact, [this.why]);
  final double score;

  /// Letter for letter (the word, or part of one).
  final bool exact;
  final String? why;
}

/// A field to search, with how much it counts.
class Field {
  const Field(this.text, this.weight, [this.name]);
  final String text;
  final double weight;

  /// "category", "project": said in the reason ("Food (category)").
  final String? name;
}

_Match _matchTerm(String term, List<Field> fields) {
  var best = const _Match(0, false);
  void take(_Match m) {
    if (m.score > best.score) best = m;
  }

  for (final f in fields) {
    final words = _words(f.text);
    final glued = words.join();
    for (final w in words) {
      if (w == term) {
        take(_Match(1.0 * f.weight, true));
      } else if (w.startsWith(term) && term.length >= 2) {
        take(_Match(0.85 * f.weight, true));
      } else if (term.length >= 3 && w.contains(term)) {
        take(_Match(0.6 * f.weight, true));
      }
    }
    // "gridnovatech" for "gridnova tech", "2.5d" for "2.5 d".
    if (term.length >= 4 && glued.contains(term) && best.score == 0) {
      take(_Match(0.55 * f.weight, true));
    }
  }
  if (best.score > 0) return best;

  // Related words, and categories that mean the same thing.
  final related = {
    for (final (heads, members) in _related)
      if (heads.contains(term)) ...members,
  }..remove(term);
  if (related.isNotEmpty) {
    for (final f in fields) {
      for (final w in _words(f.text)) {
        if (related.contains(w)) {
          final why = f.name == 'category'
              ? '${_cap(w)} (category)'
              : '"${_cap(w)}" for "$term"';
          take(_Match(0.55 * f.weight, false, why));
        }
      }
    }
  }
  // Close spellings: "hostingr" for "hostinger", "mahes" for "mahesh".
  if (term.length >= 4) {
    final limit = term.length >= 8 ? 2 : 1;
    for (final f in fields) {
      for (final w in _words(f.text)) {
        if (w.length < 3) continue;
        final d = editDistance(term, w, limit);
        final prefix = w.length > term.length
            ? editDistance(term, w.substring(0, term.length), limit)
            : limit + 1;
        if (d <= limit || prefix <= limit - (limit > 1 ? 1 : 0)) {
          take(
            _Match(
              (d <= limit ? 0.5 : 0.4) * f.weight,
              false,
              'Close to "${_cap(w)}"',
            ),
          );
        }
      }
    }
  }
  return best;
}

String _cap(String w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1);

class Hit<T> {
  Hit(this.item, this.score, this.exact, this.why);
  final T item;
  final double score;

  /// Every word matched letter for letter.
  final bool exact;

  /// Why it was shown, when it wasn't an exact match.
  final List<String> why;
}

/// Scores an item's fields against the query's words and phrases. Null if
/// it doesn't match.
Hit<T>? scoreFields<T>(T item, ParsedQuery q, List<Field> fields) {
  final all = fields.map((f) => _fold(f.text)).join(' ');
  for (final p in q.phrases) {
    if (!all.contains(p)) return null;
  }
  var score = q.phrases.length * 2.0;
  var exact = true;
  final why = <String>[];
  for (final t in q.terms) {
    final m = _matchTerm(t, fields);
    if (m.score == 0) return null;
    score += m.score;
    if (!m.exact) {
      exact = false;
      if (m.why != null && !why.contains(m.why)) why.add(m.why!);
    }
  }
  return Hit(item, score, exact, why);
}

class SearchResult<T> {
  SearchResult(this.query, this.exact, this.maybe);
  final ParsedQuery query;

  /// Letter-for-letter matches, best first.
  final List<Hit<T>> exact;

  /// Close spellings, related words and categories.
  final List<Hit<T>> maybe;

  int get length => exact.length + maybe.length;
}

/// Searches ledger entries.
SearchResult<Txn> searchTxns(
  NectarBook book,
  String raw, {
  required DateTime today,
}) {
  final q = parseQuery(raw, today: today);
  final eb = effectiveBusiness(book);
  final exact = <Hit<Txn>>[], maybe = <Hit<Txn>>[];
  for (final t in book.txns) {
    if (q.from != null && (t.date.isBefore(q.from!) || t.date.isAfter(q.to!))) {
      continue;
    }
    if (q.min != null && t.amount < q.min!) continue;
    if (q.max != null && t.amount > q.max!) continue;
    if (q.types.isNotEmpty && !q.types.contains(t.type)) continue;
    if (q.claimOnly && t.claim != Claim.toClaim) continue;
    if (q.businessOnly && t.business == null) continue;
    final tag = t.business;
    final project = eb.project(tag?.projectId);
    final h = scoreFields(t, q, [
      Field(t.description, 3),
      Field(book.party(t.partyId)?.name ?? '', 2.5, 'person'),
      Field(t.category ?? '', 2, 'category'),
      Field(book.account(t.accountId)?.name ?? '', 1.5, 'account'),
      Field(book.account(t.toAccountId)?.name ?? '', 1.2, 'account'),
      Field(t.entity ?? '', 1.5, 'company'),
      Field(t.notes ?? '', 1),
      Field(
        [
          project?.code,
          project?.name,
          eb.vendor(tag?.vendorId ?? '')?.name,
          eb.line(tag?.lineId)?.item,
        ].whereType<String>().join(' '),
        2.5,
        'project',
      ),
      Field(t.type.label, 0.8),
    ]);
    if (h == null) continue;
    (h.exact ? exact : maybe).add(h);
  }
  int byScore(Hit<Txn> a, Hit<Txn> b) {
    final c = b.score.compareTo(a.score);
    return c != 0 ? c : b.item.date.compareTo(a.item.date);
  }

  exact.sort(byScore);
  maybe.sort(byScore);
  return SearchResult(q, exact, maybe);
}

/// Business things that aren't ledger entries: projects and vendors.
SearchResult<Object> searchBusiness(
  NectarBook book,
  String raw, {
  required DateTime today,
}) {
  final q = parseQuery(raw, today: today);
  final eb = effectiveBusiness(book);
  final exact = <Hit<Object>>[], maybe = <Hit<Object>>[];
  if (q.terms.isEmpty && q.phrases.isEmpty) {
    return SearchResult(q, exact, maybe);
  }
  void add(Hit<Object>? h) {
    if (h == null) return;
    (h.exact ? exact : maybe).add(h);
  }

  for (final p in eb.projects) {
    add(
      scoreFields<Object>(p, q, [
        Field(p.code, 3),
        Field(p.name, 3),
        Field(p.client ?? '', 2, 'client'),
        Field(p.company ?? '', 1.5, 'company'),
        Field(p.status.label, 1),
      ]),
    );
  }
  for (final v in eb.vendors) {
    add(
      scoreFields<Object>(v, q, [
        Field(v.name, 3),
        Field(v.services ?? '', 2),
        Field(v.type ?? '', 1),
        Field(
          eb.lines
              .where((l) => l.vendorId == v.id)
              .map((l) => l.item)
              .join(' '),
          1,
        ),
      ]),
    );
  }
  exact.sort((a, b) => b.score.compareTo(a.score));
  maybe.sort((a, b) => b.score.compareTo(a.score));
  return SearchResult(q, exact, maybe);
}

/// The query with one understood part taken out (closing its chip).
String withoutPart(String raw, Understood u) {
  final i = raw.toLowerCase().replaceAll(',', '').indexOf(u.text.toLowerCase());
  if (i < 0) return raw;
  final clean = raw.replaceAll(',', '');
  return (clean.substring(0, i) + clean.substring(i + u.text.length))
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

import 'dart:math';

import 'model.dart';
import 'money.dart';
import 'search.dart' show editDistance;

enum Confidence { high, medium, low }

/// What Nectar understood from one sentence. Every field can be changed on
/// the confirm card before it is saved.
class Draft {
  Draft({required this.text, required this.date});

  final String text;
  DateTime date;
  TxnType type = TxnType.expense;
  Paise? amount;
  String? accountId;
  String? toAccountId;
  String description = '';
  String? category;
  String? entity;
  Claim claim = Claim.none;

  /// What to claim back, when it isn't the whole bill (see
  /// [Txn.claimAmount]).
  Paise? claimAmount;
  String? partyId;
  String? recurringId;

  /// Counts in monthly spend (null = let Nectar decide).
  bool? inSpend;

  /// The id the entry will get, chosen early so a bill can be attached
  /// before it's saved. Null: one is picked on save.
  String? id;

  /// A person named in the sentence. It only becomes [partyId] when money
  /// is owed (lent, borrowed...) or the expense was paid for them.
  String? mentionedPartyId;

  /// How sure Nectar is about each field: type, amount, account, toAccount,
  /// category, entity, party, date, description.
  final Map<String, Confidence> confidence = {};

  /// Words whose spelling Nectar corrected, as "typed → used".
  final List<String> spellingFixed = [];

  /// Fields to highlight on the confirm card.
  List<String> get toCheck => [
    for (final e in confidence.entries)
      if (e.value != Confidence.high) e.key,
    if (amount == null) 'amount',
    if (accountId == null) 'account',
    if (type == TxnType.transfer && toAccountId == null) 'toAccount',
    if (type.needsParty && partyId == null) 'party',
  ];

  bool get isComplete =>
      amount != null &&
      accountId != null &&
      (type != TxnType.transfer || toAccountId != null) &&
      (!type.needsParty || partyId != null);
}

/// Reads a typed or spoken sentence into a [Draft].
///
/// It works offline from your own history: amounts, dates, account names and
/// keywords are read directly, and category, entity, party and account are
/// filled from the most similar past entries. Every confirmed entry becomes
/// history, so corrections teach it.
class QuickEntry {
  QuickEntry({
    required this.accounts,
    this.parties = const [],
    this.recurring = const [],
    this.entities = const ['Personal', 'CAX', 'C4B', 'Antcep', 'Gridnova'],
    this.categories = const [],
    List<Txn> history = const [],
    DateTime Function()? clock,
    this.entityOn,
  }) : _clock = clock ?? DateTime.now,
       _history = List.of(history) {
    _buildAccountIndex();
    _reindex();
  }

  final List<Account> accounts;
  final List<Party> parties;
  final List<Recurring> recurring;
  final List<String> entities;

  /// Your category names; keyword guesses outside this list are skipped.
  final List<String> categories;

  /// The company name to use on a date, e.g. "C4B" → "Gridnova" after the
  /// rename date.
  final String Function(String entity, DateTime date)? entityOn;
  final DateTime Function() _clock;
  final List<Txn> _history;

  late final List<_Phrase> _accountPhrases;
  final Map<String, double> _idf = {};
  final List<Set<String>> _historyTokens = [];

  /// The words you use in descriptions, and how often: what spelling is
  /// corrected towards.
  final Map<String, int> _vocab = {};

  /// Adds a confirmed entry so later drafts learn from it.
  void learn(Txn t) {
    _history.add(t);
    _reindex();
  }

  Draft parse(String input) {
    final now = dateOnly(_clock());
    final d = Draft(text: input, date: now);
    final words = _tokenize(input);
    final used = List<bool>.filled(words.length, false);
    final lower = [for (final w in words) w.toLowerCase()];

    _readDate(d, lower, used, now);
    _readAmount(d, words, lower, used);
    final mentions = _readAccounts(lower, used);
    _readType(d, lower, mentions);
    _placeAccounts(d, lower, mentions);
    _readEntity(d, lower, used);
    _readParty(d, lower, used);
    final rec = _readRecurring(d, lower);

    d.description = _spell(d, _describe(words, used));
    _fromHistory(d, rec);
    _fillDefaults(d);
    return d;
  }

  // ---------------------------------------------------------------- date

  static const _months = [
    'jan',
    'feb',
    'mar',
    'apr',
    'may',
    'jun',
    'jul',
    'aug',
    'sep',
    'oct',
    'nov',
    'dec',
  ];
  static const _weekdays = [
    'monday',
    'tuesday',
    'wednesday',
    'thursday',
    'friday',
    'saturday',
    'sunday',
  ];

  /// [t] is [word], or a typo of it: one letter off in words of 6 or
  /// more letters, two in longer ones ("yeseterday", "firday", "decmber").
  /// Real words that happen to be close ("sundae", "toddy") don't count.
  static bool near(String t, String word) {
    if (t == word) return true;
    if (const {'sundae', 'toddy', 'mondays', 'monkey'}.contains(t)) {
      return false;
    }
    if (t.length < 5 || word.length < 5) return false;
    if (!RegExp(r'^[a-z]+$').hasMatch(t)) return false;
    final allowed = word.length >= 9 ? 2 : (word.length >= 6 ? 1 : 0);
    if (allowed == 0) {
      // "today": only letters swapped or one left out ("todya", "tody").
      return word == 'today' &&
          (t.length == 5 || t.length == 4) &&
          editDistance(t, word, 1) <= 1 &&
          t[0] == 't';
    }
    return editDistance(t, word, allowed) <= allowed;
  }

  void _readDate(Draft d, List<String> w, List<bool> used, DateTime now) {
    for (var i = 0; i < w.length; i++) {
      final t = w[i];
      if (near(t, 'today')) {
        used[i] = true;
        d.confidence['date'] = Confidence.high;
        return;
      }
      if (near(t, 'yesterday')) {
        used[i] = true;
        if (i > 1 && near(w[i - 1], 'before') && w[i - 2] == 'day') {
          used[i - 1] = used[i - 2] = true;
          d.date = now.subtract(const Duration(days: 2));
        } else {
          d.date = now.subtract(const Duration(days: 1));
        }
        _markOn(w, used, i);
        d.confidence['date'] = Confidence.high;
        return;
      }
      final wd = _weekdays.indexWhere(
        (x) => t == x || t == x.substring(0, 3) || near(t, x),
      );
      if (wd >= 0 && t.length >= 3) {
        var diff = (now.weekday - 1 - wd) % 7;
        if (diff == 0) diff = 7;
        d.date = now.subtract(Duration(days: diff));
        used[i] = true;
        _markOn(w, used, i);
        d.confidence['date'] = Confidence.medium;
        return;
      }
      // 23/11 or 23-11 or 23/11/2026
      final slash = RegExp(r'^(\d{1,2})[/-](\d{1,2})(?:[/-](\d{2,4}))?$')
          .firstMatch(t);
      if (slash != null) {
        final day = int.parse(slash.group(1)!);
        final month = int.parse(slash.group(2)!);
        if (day >= 1 && day <= 31 && month >= 1 && month <= 12) {
          d.date = _pickYear(now, month, day, slash.group(3));
          used[i] = true;
          _markOn(w, used, i);
          d.confidence['date'] = Confidence.high;
          return;
        }
      }
      // "23 nov" / "nov 23" / "23rd nov" / "23 decmber"
      final m = _monthIndex(t) ?? _nearMonth(t);
      if (m != null) {
        int? day;
        var di = -1;
        if (i > 0) {
          day = _dayNumber(w[i - 1]);
          if (day != null) di = i - 1;
        }
        if (day == null && i + 1 < w.length) {
          day = _dayNumber(w[i + 1]);
          if (day != null) di = i + 1;
        }
        if (day != null) {
          d.date = _pickYear(now, m, day, null);
          used[i] = used[di] = true;
          _markOn(w, used, min(i, di));
          d.confidence['date'] = Confidence.high;
          return;
        }
      }
    }
  }

  void _markOn(List<String> w, List<bool> used, int i) {
    if (i > 0 && w[i - 1] == 'on') used[i - 1] = true;
  }

  int? _monthIndex(String t) {
    if (t.length < 3) return null;
    final i = _months.indexWhere((m) => t.startsWith(m));
    if (i < 0) return null;
    // "mar" also starts "market"; only accept month words.
    const full = [
      'january',
      'february',
      'march',
      'april',
      'may',
      'june',
      'july',
      'august',
      'september',
      'october',
      'november',
      'december',
      'sept',
    ];
    if (t.length == 3 || full.contains(t)) return i + 1;
    return null;
  }

  /// A misspelt month name: "decmber", "novmber" (only beside a day
  /// number, so it's surely a date).
  int? _nearMonth(String t) {
    const full = [
      'january',
      'february',
      'march',
      'april',
      'may',
      'june',
      'july',
      'august',
      'september',
      'october',
      'november',
      'december',
    ];
    final i = full.indexWhere((m) => m.length >= 6 && near(t, m));
    return i < 0 ? null : i + 1;
  }

  int? _dayNumber(String t) {
    final m = RegExp(r'^(\d{1,2})(st|nd|rd|th)?$').firstMatch(t);
    if (m == null) return null;
    final v = int.parse(m.group(1)!);
    return v >= 1 && v <= 31 ? v : null;
  }

  DateTime _pickYear(DateTime now, int month, int day, String? year) {
    if (year != null) {
      var y = int.parse(year);
      if (y < 100) y += 2000;
      return DateTime.utc(y, month, day);
    }
    final thisYear = DateTime.utc(now.year, month, day);
    // A date more than a week ahead is almost always last year's.
    return thisYear.isAfter(now.add(const Duration(days: 7)))
        ? DateTime.utc(now.year - 1, month, day)
        : thisYear;
  }

  // -------------------------------------------------------------- amount

  void _readAmount(
    Draft d,
    List<String> words,
    List<String> w,
    List<bool> used,
  ) {
    final found = <(int, Paise, bool)>[]; // index, amount, explicit
    for (var i = 0; i < w.length; i++) {
      if (used[i]) continue;
      var t = w[i];
      var explicit = false;
      if ((t == 'rs' || t == 'rs.' || t == '₹' || t == 'inr') &&
          i + 1 < w.length) {
        continue; // the number after it is read on the next step
      }
      if (i > 0 && const {'rs', 'rs.', '₹', 'inr'}.contains(w[i - 1])) {
        explicit = true;
      }
      if (t.startsWith('₹') || t.startsWith('rs')) explicit = true;
      if (RegExp(r'\d(k|l|lakh|lakhs|lac)$').hasMatch(t)) explicit = true;
      // A unit written as its own word: "1.5 lakh", "13 k".
      if (i + 1 < w.length &&
          const {'k', 'lakh', 'lakhs', 'lac', 'l'}.contains(w[i + 1]) &&
          RegExp(r'^\d').hasMatch(t)) {
        t = '$t${w[i + 1] == 'l' ? 'l' : w[i + 1]}';
        explicit = true;
      }
      Paise? p = parseAmountToken(t);
      if (p == null && RegExp(r'^[\d.,]+([+\-*/][\d.,]+)+$').hasMatch(t)) {
        final v = evaluateArithmetic(t);
        if (v != null && v > 0) {
          p = rupeesToPaise(v);
          explicit = true;
        }
      }
      if (p == null || p <= 0) continue;
      found.add((i, p, explicit));
    }
    if (found.isEmpty) return;
    // "20L" next to another number is litres, not lakhs ("petrol 20L 2289").
    final plain = found.where((f) => !RegExp(r'\dl$').hasMatch(w[f.$1]));
    if (plain.isNotEmpty && plain.length < found.length) {
      found.retainWhere((f) => !RegExp(r'\dl$').hasMatch(w[f.$1]));
    }
    found.sort((a, b) {
      if (a.$3 != b.$3) return a.$3 ? -1 : 1;
      return b.$2.compareTo(a.$2);
    });
    final pick = found.first;
    d.amount = pick.$2;
    used[pick.$1] = true;
    if (pick.$1 > 0 &&
        const {'rs', 'rs.', '₹', 'inr'}.contains(w[pick.$1 - 1])) {
      used[pick.$1 - 1] = true;
    }
    if (pick.$1 + 1 < w.length &&
        const {
          'k',
          'lakh',
          'lakhs',
          'lac',
          'l',
          'rs',
          'rupees',
          'inr',
        }.contains(w[pick.$1 + 1])) {
      used[pick.$1 + 1] = true;
    }
    final ambiguous = found.length > 1 && !pick.$3;
    d.confidence['amount'] = ambiguous ? Confidence.medium : Confidence.high;
  }

  // ------------------------------------------------------------ accounts

  static const _generic = {
    'bank',
    'cc',
    'card',
    'credit',
    'wallet',
    'account',
    'savings',
    'current',
    'a/c',
    'ac',
    'the',
    'my',
    '-',
  };

  void _buildAccountIndex() {
    final wordOwners = <String, Set<String>>{};
    for (final a in accounts) {
      for (final n in [a.name, ...a.aliases]) {
        for (final word in _tokenize(n.toLowerCase())) {
          if (_generic.contains(word) || word.length < 2) continue;
          wordOwners.putIfAbsent(word, () => {}).add(a.id);
        }
      }
    }
    final phrases = <_Phrase>[];
    for (final a in accounts) {
      for (final n in [a.name, ...a.aliases]) {
        final toks = _tokenize(n.toLowerCase());
        phrases.add(_Phrase(toks, {a.id}));
        final core = toks.where((t) => !_generic.contains(t)).toList();
        if (core.length >= 2) phrases.add(_Phrase(core, {a.id}));
      }
    }
    for (final e in wordOwners.entries) {
      phrases.add(_Phrase([e.key], e.value));
    }
    phrases.sort((x, y) => y.words.length.compareTo(x.words.length));
    _accountPhrases = phrases;
  }

  List<_Mention> _readAccounts(List<String> w, List<bool> used) {
    final mentions = <_Mention>[];
    final cardWords = w.any((t) => const {'card', 'cc', 'credit'}.contains(t));
    for (var i = 0; i < w.length; i++) {
      if (used[i]) continue;
      for (final p in _accountPhrases) {
        if (i + p.words.length > w.length) continue;
        var ok = true;
        for (var k = 0; k < p.words.length; k++) {
          if (used[i + k] || !_sameAccountWord(w[i + k], p.words[k])) {
            ok = false;
            break;
          }
        }
        if (!ok) continue;
        var owners = p.owners;
        if (owners.length > 1) {
          // "hdfc" alone: a card if the sentence talks about a card,
          // otherwise the bank account.
          final pref = owners.where((id) {
            final a = accounts.firstWhere((x) => x.id == id);
            return cardWords ? a.isCard : !a.isCard;
          }).toSet();
          if (pref.length == 1) owners = pref;
        }
        var end = i + p.words.length;
        // Swallow a trailing generic word: "mayura card", "hdfc bank".
        while (end < w.length && _generic.contains(w[end]) && !used[end]) {
          end++;
        }
        for (var k = i; k < end; k++) {
          used[k] = true;
        }
        String? prep;
        if (i > 0 &&
            const {
              'from',
              'on',
              'via',
              'using',
              'with',
              'by',
              'through',
              'to',
              'into',
              'in',
            }.contains(w[i - 1])) {
          prep = w[i - 1];
          used[i - 1] = true;
        }
        const billWords = {
          'bill',
          'bills',
          'payment',
          'due',
          'topup',
          'top-up',
        };
        // "hdfc rupay card bill": the word card between them.
        if (end + 1 < w.length &&
            w[end] == 'card' &&
            billWords.contains(w[end + 1])) {
          used[end] = true;
          end++;
        }
        var billAfter = end < w.length && billWords.contains(w[end]);
        if (billAfter) used[end] = true;
        // "Bill payment HDFC Rupay": a card's bill, said before its name.
        final isCard = owners.any(
          (id) => accounts.any((a) => a.id == id && a.isCard),
        );
        if (!billAfter &&
            isCard &&
            prep == null &&
            i > 0 &&
            (w[i - 1] == 'bill' ||
                (w[i - 1] == 'payment' && i > 1 && w[i - 2] == 'bill') ||
                (w[i - 1] == 'paid' && i > 1 && w[i - 2] == 'bill'))) {
          billAfter = true;
        }
        mentions.add(_Mention(owners, prep, i, billAfter));
        i = end - 1;
        break;
      }
    }
    return mentions;
  }

  /// An account word, or a typo of it one letter off ("rupya", "mayrua",
  /// "induisnd"); short words must match exactly.
  bool _sameAccountWord(String typed, String word) {
    if (typed == word) return true;
    if (typed.length < 5 || word.length < 5) return false;
    if (!RegExp(r'^[a-z]+$').hasMatch(typed)) return false;
    return editDistance(typed, word, 1) <= 1;
  }

  void _placeAccounts(Draft d, List<String> w, List<_Mention> ms) {
    String? one(_Mention m) => m.owners.length == 1 ? m.owners.first : null;
    if (d.type == TxnType.transfer) {
      _Mention? to, from;
      for (final m in ms) {
        if (m.prep == 'to' || m.prep == 'into' || m.billAfter) to ??= m;
        if (m.prep == 'from') from ??= m;
      }
      from ??= ms
          .where((m) => m != to && !m.owners.containsAll(to?.owners ?? {}))
          .firstOrNull;
      if (to == null && ms.length >= 2) {
        // "phonepe top up 40k from rbl": the account after "from" pays,
        // the other one receives.
        final f = ms.where((m) => m.prep == 'from').firstOrNull;
        from = f ?? ms.first;
        to = ms.firstWhere((m) => m != from);
      }
      if (to == null && ms.length == 1) {
        // "phonepe topup 40000": the one named account receives.
        to = ms.first;
        from = null;
      }
      if (to != null) {
        d.toAccountId = one(to);
        d.confidence['toAccount'] = d.toAccountId == null
            ? Confidence.low
            : Confidence.high;
      }
      if (from != null) {
        d.accountId = one(from);
        d.confidence['account'] = d.accountId == null
            ? Confidence.low
            : Confidence.high;
      }
      return;
    }
    if (ms.isNotEmpty) {
      // "PhonePe loading charge on IndusInd": the paying account is the one
      // after on/from/via, not the first name in the sentence.
      final paying = ms.where(
        (m) => const {
          'on',
          'from',
          'via',
          'using',
          'with',
          'by',
          'through',
        }.contains(m.prep),
      );
      d.accountId = one(paying.isNotEmpty ? paying.first : ms.first);
      d.confidence['account'] = d.accountId == null
          ? Confidence.low
          : Confidence.high;
    }
  }

  // ---------------------------------------------------------------- type

  void _readType(Draft d, List<String> w, List<_Mention> ms) {
    final s = ' ${w.join(' ')} ';
    bool has(String p) => RegExp(p).hasMatch(s);
    TxnType? t;
    if (has(
          r' (got back|paid me back|returned me|received back|reimburs\w*) ',
        ) ||
        _theyPaidBack(w)) {
      t = TxnType.gotBack;
    } else if (has(r' (lent|lend|loaned) ')) {
      t = TxnType.lent;
    } else if (has(r' (borrowed|borrow|took loan) ')) {
      t = TxnType.borrowed;
    } else if (has(r' (repaid|repay|paid back|returned to) ')) {
      t = TxnType.repaid;
    } else if (has(r' (refund|refunded|reversal|reversed) ')) {
      t = TxnType.refund;
    } else if (has(r' (fee|fees|charge|charges|gst) ')) {
      t = null; // "wallet load fee" is an expense, not a top-up
    } else if (ms.any((m) => m.billAfter) ||
        has(r' (transfer|transferred|moved) ') && ms.isNotEmpty ||
        has(r' (top up|topup|top-up|load|loaded|recharge) ') &&
            ms.any((m) => m.owners.any(_isWallet)) ||
        ms.length >= 2 && ms.any((m) => m.prep == 'to' || m.prep == 'into')) {
      t = TxnType.transfer;
    } else if (has(
      r' (salary|income|got paid|interest credited|cashback|credited) ',
    )) {
      t = TxnType.income;
    }
    if (t != null) {
      d.type = t;
      d.confidence['type'] = Confidence.high;
    }
  }

  /// "Ummi paid back 500", "Sajan returned 2000", "Vinod gave back": a
  /// person's name right before it means they paid you back. "paid back
  /// Ummi", "I repaid Vappi", "returned to Sajan" stay your repayment.
  bool _theyPaidBack(List<String> w) {
    final names = <String>{
      for (final p in parties) ..._tokenize(p.name.toLowerCase()),
    }..removeAll(const {'i', 'me', 'we', 'my', 'the', 'and'});
    for (var i = 1; i < w.length; i++) {
      final two = i + 1 < w.length ? '${w[i]} ${w[i + 1]}' : '';
      final back =
          two == 'paid back' ||
          two == 'gave back' ||
          two == 'sent back' ||
          w[i] == 'repaid' ||
          w[i] == 'returned';
      if (!back) continue;
      // "returned to Sajan": that's you returning it.
      final after = w[i] == 'repaid' || w[i] == 'returned' ? i + 1 : i + 2;
      if (after < w.length && w[after] == 'to') continue;
      if (names.contains(w[i - 1])) return true;
    }
    return false;
  }

  bool _isWallet(String id) =>
      accounts.firstWhere((a) => a.id == id).kind == AccountKind.wallet;

  // -------------------------------------------------------------- entity

  void _readEntity(Draft d, List<String> w, List<bool> used) {
    for (var i = 0; i < w.length; i++) {
      if (used[i]) continue;
      for (final e in entities) {
        final ew = _tokenize(e.toLowerCase());
        if (i + ew.length > w.length) continue;
        var ok = true;
        for (var k = 0; k < ew.length; k++) {
          if (w[i + k] != ew[k]) ok = false;
        }
        if (!ok) continue;
        d.entity = e;
        d.confidence['entity'] = Confidence.high;
        // "for CAX" is a tag; "CAX office lunch" keeps the word.
        if (i > 0 && w[i - 1] == 'for') {
          used[i - 1] = true;
          for (var k = 0; k < ew.length; k++) {
            used[i + k] = true;
          }
        }
        return;
      }
    }
  }

  // --------------------------------------------------------------- party

  void _readParty(Draft d, List<String> w, List<bool> used) {
    Party? best;
    var bestLen = 0;
    var at = -1;
    for (final p in parties) {
      final pw = _tokenize(p.name.toLowerCase());
      if (pw.isEmpty) continue;
      for (var i = 0; i + pw.length <= w.length; i++) {
        var ok = true;
        for (var k = 0; k < pw.length; k++) {
          if (w[i + k] != pw[k]) ok = false;
        }
        if (ok && pw.length > bestLen) {
          best = p;
          bestLen = pw.length;
          at = i;
        }
      }
    }
    if (best == null) {
      final first = <String, List<Party>>{};
      for (final p in parties) {
        final pw = _tokenize(p.name.toLowerCase());
        if (pw.length > 1 && pw.first.length > 2) {
          first.putIfAbsent(pw.first, () => []).add(p);
        }
      }
      for (var i = 0; i < w.length; i++) {
        final c = first[w[i]];
        final exact = parties.any((p) => normalizeName(p.name) == w[i]);
        if (c != null && c.length == 1 && !exact) {
          best = c.first;
          at = i;
          break;
        }
      }
    }
    if (best == null) return;
    // On a plain expense a name is just part of the description
    // ("food with Firu and Neethu"); it becomes the party only for money
    // owed, or when the expense was paid for someone ("paid for Neethu").
    d.mentionedPartyId = best.id;
    final paidFor = at > 0 && w[at - 1] == 'for';
    if (d.type.needsParty || paidFor) {
      d.partyId = best.id;
      d.confidence['party'] = d.type.needsParty
          ? Confidence.high
          : Confidence.medium;
    }
    if (d.type.needsParty &&
        at > 0 &&
        const {'to', 'from'}.contains(w[at - 1])) {
      used[at - 1] = true;
    }
  }

  // ----------------------------------------------------------- recurring

  Recurring? _readRecurring(Draft d, List<String> w) {
    final s = ' ${w.join(' ')} ';
    Recurring? best;
    var bestLen = 0;
    for (final r in recurring) {
      for (final m in r.matchWords) {
        final mw = _tokenize(m.toLowerCase()).join(' ');
        if (mw.isEmpty) continue;
        if (s.contains(' $mw ') && mw.length > bestLen) {
          best = r;
          bestLen = mw.length;
        }
      }
    }
    if (best == null) return null;
    d.recurringId = best.id;
    if (d.amount == null) {
      d.amount = best.amount;
      d.confidence['amount'] = Confidence.medium;
    }
    if (!d.confidence.containsKey('type')) {
      d.type = best.type;
      d.confidence['type'] = Confidence.high;
    }
    if (d.accountId == null) {
      d.accountId = best.accountId;
      d.confidence['account'] = Confidence.high;
    }
    d.category ??= best.category;
    if (best.category != null) d.confidence['category'] = Confidence.high;
    if (d.entity == null && best.entity != null) {
      d.entity = best.entity;
      d.confidence['entity'] = Confidence.high;
    }
    if (d.partyId == null && best.partyId != null) d.partyId = best.partyId;
    return best;
  }

  // ------------------------------------------------------------- history

  static const _stop = {
    'the',
    'a',
    'an',
    'for',
    'to',
    'of',
    'and',
    'at',
    'in',
    'on',
    'with',
    'from',
    'by',
    'paid',
    'pay',
    'bought',
    'buy',
    'spent',
    'me',
    'my',
    'i',
    'is',
    'was',
    'via',
    'using',
    'self',
    '-',
    '&',
    'rs',
    'inr',
  };

  Set<String> _keyTokens(String s) => {
    for (final t in _tokenize(s.toLowerCase()))
      if (!_stop.contains(t) &&
          t.length > 1 &&
          !RegExp(r'^[\d.,₹]+$').hasMatch(t))
        _stem(t),
  };

  String _stem(String t) {
    if (t.length > 4 && t.endsWith('es')) return t.substring(0, t.length - 2);
    if (t.length > 3 && t.endsWith('s')) return t.substring(0, t.length - 1);
    return t;
  }

  void _reindex() {
    _historyTokens
      ..clear()
      ..addAll(
        _history.map((t) => _keyTokens('${t.description} ${t.notes ?? ''}')),
      );
    final df = <String, int>{};
    for (final toks in _historyTokens) {
      for (final t in toks) {
        df[t] = (df[t] ?? 0) + 1;
      }
    }
    _vocab.clear();
    for (final t in _history) {
      for (final w in RegExp(
        r'[a-z]+',
      ).allMatches(t.description.toLowerCase()).map((m) => m[0]!)) {
        if (w.length >= 3) _vocab[w] = (_vocab[w] ?? 0) + 1;
      }
    }
    final n = max(_historyTokens.length, 1);
    _idf
      ..clear()
      ..addAll({
        for (final e in df.entries) e.key: log((n + 1) / (e.value + 0.5)),
      });
  }

  void _fromHistory(Draft d, Recurring? rec) {
    final q = _keyTokens(d.text);
    if (q.isEmpty || _history.isEmpty) return;
    final scored = <(double, Txn)>[];
    final qWeight = q.fold<double>(0, (s, t) => s + (_idf[t] ?? 1.5));
    for (var i = 0; i < _history.length; i++) {
      final h = _historyTokens[i];
      var overlap = 0.0;
      for (final t in q) {
        if (h.contains(t)) overlap += _idf[t] ?? 1.5;
      }
      if (overlap <= 0) continue;
      final hWeight = h.fold<double>(0, (s, t) => s + (_idf[t] ?? 1.5));
      final score = overlap / sqrt(qWeight * max(hWeight, 0.001));
      scored.add((score, _history[i]));
    }
    if (scored.isEmpty) return;
    scored.sort((a, b) => b.$1.compareTo(a.$1));
    final top = scored.take(7).toList();
    final topScore = top.first.$1;

    (V?, Confidence) vote<V>(V? Function(Txn) f) {
      final tally = <V?, double>{};
      var total = 0.0;
      for (final (s, t) in top) {
        if (s < topScore * 0.5) continue;
        final w = s * s;
        tally[f(t)] = (tally[f(t)] ?? 0) + w;
        total += w;
      }
      if (tally.isEmpty) return (null, Confidence.low);
      final best = tally.entries.reduce((a, b) => a.value >= b.value ? a : b);
      final share = best.value / total;
      final c = topScore > 0.6 && share > 0.7
          ? Confidence.high
          : (topScore > 0.3 && share > 0.5
                ? Confidence.medium
                : Confidence.low);
      return (best.key, c);
    }

    if (!d.confidence.containsKey('type')) {
      final (t, c) = vote((t) => t.type);
      if (t != null && c == Confidence.high) {
        d.type = t;
        d.confidence['type'] = c;
      }
    }
    const noCategory = {TxnType.transfer, TxnType.gotBack, TxnType.borrowed};
    if (d.category == null && !noCategory.contains(d.type)) {
      final (cat, c) = vote((t) => t.category);
      final kw = _keywordCategory(d);
      if (kw != null && (c != Confidence.high || topScore < 0.8)) {
        d.category = kw;
        d.confidence['category'] = Confidence.medium;
      } else if (cat != null) {
        d.category = cat;
        d.confidence['category'] = c;
      }
    }
    if (d.entity == null && d.type != TxnType.transfer) {
      final (e, c) = vote((t) => t.entity);
      if (e != null) {
        d.entity = e;
        d.confidence['entity'] = c;
      }
    }
    if (d.accountId == null && d.type != TxnType.transfer) {
      final (a, c) = vote((t) => t.accountId);
      if (a != null) {
        d.accountId = a;
        d.confidence['account'] = c == Confidence.high ? Confidence.medium : c;
      }
    }
    if (d.partyId == null && d.type.needsParty && d.mentionedPartyId != null) {
      d.partyId = d.mentionedPartyId;
      d.confidence['party'] = Confidence.high;
    }
    if (d.partyId == null && d.type.needsParty) {
      final (p, c) = vote((t) => t.type.needsParty ? t.partyId : null);
      if (p != null) {
        d.partyId = p;
        d.confidence['party'] = c;
      }
    }
    if (d.entity != null && d.type == TxnType.expense) {
      final (cl, _) = vote((t) => t.entity == d.entity ? t.claim : null);
      if (cl != null) d.claim = cl;
    }
  }

  // ------------------------------------------------------------ defaults

  // Checked in order: the first group with a matching word wins.
  static const _olderCategory = {
    'Clothing and Footwear': 'Shopping and Personal Care',
    'Cosmetics and Grooming': 'Shopping and Personal Care',
    'Home and Kitchen': 'Home Care',
  };

  static const _keywordCategories = {
    'Bank Charges and Interest': [
      'fee',
      'fees',
      'charge',
      'charges',
      'imps',
      'neft',
      'penalty',
    ],
    'Interest Earned': ['interest', 'cashback'],
    'Fuel': ['petrol', 'diesel', 'fuel'],
    'Groceries': [
      'grocery',
      'groceries',
      'groxery',
      'vegetable',
      'vegetables',
      'banana',
      'fruit',
      'bigbasket',
      'zepto',
      'blinkit',
      'milk',
      'curd',
    ],
    'Travel and Transport': [
      'uber',
      'ola',
      'rapido',
      'metro',
      'auto',
      'bus',
      'train',
      'cab',
      'flight',
      'taxi',
      'irctc',
      'redbus',
      'ticket',
      'porter',
    ],
    'Electronics and Home Appliances': [
      'earphones',
      'earbuds',
      'speaker',
      'keyboard',
      'mouse',
      'monitor',
      'cable',
      'powerbank',
      'smartwatch',
      'ipad',
      'camera',
      'mixer',
      'headphone',
      'laptop',
      'usb',
      'charger',
      'ac',
      'washing',
      'fridge',
      'tv',
    ],
    'Entertainment': ['movie', 'cinema', 'bookmyshow'],
    'Food and Dining': [
      'lunch',
      'chai',
      'dinner',
      'breakfast',
      'snack',
      'coffee',
      'tea',
      'juice',
      'food',
      'swiggy',
      'zomato',
      'restaurant',
      'meal',
      'biryani',
    ],
    'Software and Subscriptions': [
      'subscription',
      'netflix',
      'spotify',
      'icloud',
      'adobe',
      'gemini',
      'chatgpt',
      'claude',
      'hostinger',
    ],
    'Medical and Health': [
      'medicine',
      'doctor',
      'pharmacy',
      'hospital',
      'medical',
      'clinic',
    ],
    'Sports and Fitness': ['badminton', 'gym', 'turf', 'shuttle'],
    'Vehicle Upkeep and Toll': [
      'parking',
      'toll',
      'fastag',
      'service',
      'charging',
    ],
    'Clothing and Footwear': [
      'shirt',
      'tshirt',
      'shoes',
      'shoe',
      'clothes',
      'clothing',
      'myntra',
      'ajio',
      'churidar',
      'chudidar',
      'chudridar',
      'belt',
      'shorts',
      'dress',
      'jeans',
      'pant',
      'pants',
      'trousers',
      'kurta',
      'saree',
      'socks',
      'slippers',
      'footwear',
      'jacket',
    ],
    'Cosmetics and Grooming': [
      'haircut',
      'hair',
      'salon',
      'cosmetic',
      'cosmetics',
      'cream',
      'lotion',
      'perfume',
      'shampoo',
      'soap',
      'facewash',
      'nykaa',
      'makeup',
      'deodorant',
      'sunscreen',
      'moisturiser',
      'moisturizer',
      'grooming',
      'trimmer',
    ],
    'Home and Kitchen': [
      'utensil',
      'utensils',
      'cooker',
      'kadai',
      'plates',
      'cookware',
      'vessel',
      'vessels',
      'kitchen',
      'mug',
      'bedsheet',
      'pillow',
      'curtain',
      'mattress',
      'furniture',
      'bucket',
      'flask',
    ],
    'Shopping and Personal Care': ['shopping'],
    'Home Care': ['cleaner', 'tissue', 'towel', 'detergent'],
  };

  /// The category a description's words point to ("shirt" → Clothing and
  /// Footwear), or null.
  String? keywordCategoryFor(String text) =>
      _keywordCategory(Draft(text: text, date: DateTime.utc(2000)));

  String? _keywordCategory(Draft d) {
    if (d.type != TxnType.expense && d.type != TxnType.income) return null;
    final toks = _keyTokens(d.text);
    for (final e in _keywordCategories.entries) {
      var cat = e.key;
      // Books without the newer categories use the broader old one.
      if (categories.isNotEmpty && !categories.contains(cat)) {
        final older = _olderCategory[cat];
        if (older == null || !categories.contains(older)) continue;
        cat = older;
      }
      if (e.value.any((k) => toks.contains(_stem(k)))) return cat;
    }
    return null;
  }

  void _fillDefaults(Draft d) {
    if (d.category == null) {
      final kw = _keywordCategory(d);
      if (kw != null) {
        d.category = kw;
        d.confidence['category'] = Confidence.medium;
      }
    }
    if (d.accountId == null && _history.isNotEmpty) {
      // Most used account for this type, as a last resort.
      final counts = <String, int>{};
      for (final t in _history.where((t) => t.type == d.type)) {
        counts[t.accountId] = (counts[t.accountId] ?? 0) + 1;
      }
      if (counts.isNotEmpty) {
        d.accountId = counts.entries
            .reduce((a, b) => a.value >= b.value ? a : b)
            .key;
        d.confidence['account'] = Confidence.low;
      }
    }
    if (d.type == TxnType.transfer &&
        d.toAccountId != null &&
        d.accountId == null) {
      // Pay a card bill from wherever its bills usually come from.
      final counts = <String, int>{};
      for (final t in _history.where(
        (t) => t.type == TxnType.transfer && t.toAccountId == d.toAccountId,
      )) {
        counts[t.accountId] = (counts[t.accountId] ?? 0) + 1;
      }
      if (counts.isNotEmpty) {
        d.accountId = counts.entries
            .reduce((a, b) => a.value >= b.value ? a : b)
            .key;
        d.confidence['account'] = Confidence.medium;
      }
    }
    // No company word and no business pattern: it's personal.
    if (d.entity == null &&
        (d.type == TxnType.expense ||
            d.type == TxnType.income ||
            d.type == TxnType.refund)) {
      final personal = entities
          .where((e) => normalizeName(e) == 'personal')
          .firstOrNull;
      if (personal != null) {
        d.entity = personal;
        d.confidence['entity'] = Confidence.medium;
      }
    }
    if (d.entity != null &&
        d.type == TxnType.expense &&
        d.claim == Claim.none &&
        normalizeName(d.entity!) != 'personal') {
      d.claim = Claim.toClaim;
    }
    if (d.description.isEmpty) {
      String name(String? id) =>
          accounts.where((a) => a.id == id).map((a) => a.name).firstOrNull ??
          '';
      final to = accounts.where((a) => a.id == d.toAccountId).firstOrNull;
      d.description = d.type == TxnType.transfer && to != null
          ? (to.isCard
                ? '${to.name} bill payment'
                : 'Transfer to ${name(to.id)}')
          : d.type.label;
    }
    // "Bill payment HDFC Rupay": the card words went to the account, so the
    // card goes back into a description that would say only "Bill payment".
    final to = accounts.where((a) => a.id == d.toAccountId).firstOrNull;
    if (d.type == TxnType.transfer &&
        to != null &&
        to.isCard &&
        const {
          'bill',
          'bill payment',
          'bill paid',
          'bill pay',
          'card bill',
          'card bill payment',
          'cc bill',
          'cc bill payment',
          'credit card bill',
          'credit card bill payment',
          'payment',
          'card payment',
        }.contains(d.description.toLowerCase().trim())) {
      d.description = '${to.name} bill payment';
    }
    if (d.entity != null && entityOn != null) {
      d.entity = entityOn!(d.entity!, d.date);
    }
    // Closed accounts learned from history aren't offered.
    if (d.accountId != null && !accounts.any((a) => a.id == d.accountId)) {
      d.accountId = null;
    }
    if (d.toAccountId != null && !accounts.any((a) => a.id == d.toAccountId)) {
      d.toAccountId = null;
    }
    if (d.partyId != null && !parties.any((p) => p.id == d.partyId)) {
      d.partyId = null;
    }
    d.confidence.putIfAbsent('type', () => Confidence.medium);
    d.confidence.putIfAbsent('date', () => Confidence.high);
  }

  // ---------------------------------------------------------- description

  /// Corrects a misspelt word (5 letters or more) towards one you've used
  /// before: one letter off in words up to 7 letters, two in longer ones, same first letter
  /// ("movei" → "movie", "petorl" → "petrol"). Words you've used before,
  /// short words, numbers and names in capitals are left alone. A
  /// correction is flagged to check.
  String _spell(Draft d, String text) {
    if (_vocab.isEmpty || text.isEmpty) return text;
    final out = <String>[];
    for (final raw in text.split(' ')) {
      final w = raw.toLowerCase();
      // 5 letters or more: "move" isn't a typo of "movie".
      final plain = RegExp(r'^[a-z]{5,}$').hasMatch(w);
      // "IBM", "CAX": capitals are a name or a code, not a typo.
      final caps = raw.length > 1 && raw == raw.toUpperCase();
      if (!plain || caps || _vocab.containsKey(w)) {
        out.add(raw);
        continue;
      }
      final allowed = w.length >= 8 ? 2 : 1;
      String? best;
      var bestCount = 0;
      var tie = false;
      for (final e in _vocab.entries) {
        if (e.value < 2 || e.key[0] != w[0]) continue;
        if ((e.key.length - w.length).abs() > allowed) continue;
        if (editDistance(w, e.key, allowed) > allowed) continue;
        if (e.value > bestCount) {
          best = e.key;
          bestCount = e.value;
          tie = false;
        } else if (e.value == bestCount) {
          tie = true;
        }
      }
      if (best == null || tie) {
        out.add(raw);
        continue;
      }
      final fixed = raw[0] == raw[0].toUpperCase()
          ? best[0].toUpperCase() + best.substring(1)
          : best;
      d.spellingFixed.add('$raw → $fixed');
      out.add(fixed);
    }
    if (d.spellingFixed.isNotEmpty) {
      d.confidence['description'] = Confidence.medium;
    }
    return out.join(' ');
  }

  String _describe(List<String> words, List<bool> used) {
    final kept = [
      for (var i = 0; i < words.length; i++)
        if (!used[i]) words[i],
    ];
    while (kept.isNotEmpty &&
        const {
          'for',
          'on',
          'from',
          'to',
          'via',
          'with',
          'by',
          'paid',
          'spent',
          'of',
          'and',
          'at',
          'rs',
          '-',
        }.contains(kept.last.toLowerCase())) {
      kept.removeLast();
    }
    while (kept.isNotEmpty &&
        const {
          'paid',
          'spent',
          'for',
          'on',
          '-',
        }.contains(kept.first.toLowerCase())) {
      kept.removeAt(0);
    }
    if (kept.isEmpty) return '';
    final s = kept.join(' ');
    return s[0].toUpperCase() + s.substring(1);
  }
}

class _Phrase {
  _Phrase(this.words, this.owners);
  final List<String> words;
  final Set<String> owners;
}

class _Mention {
  _Mention(this.owners, this.prep, this.index, this.billAfter);
  final Set<String> owners;
  final String? prep;
  final int index;
  final bool billAfter;
}

/// Splits on spaces and light punctuation, keeping amounts like "21,600",
/// "1.5k", "240+390" and "23/11" whole.
List<String> _tokenize(String s) => s
    .replaceAll(RegExp(r'[“”"!?;()\[\]]'), ' ')
    .replaceAll(RegExp(r'(?<!\d),|,(?!\d)'), ' ')
    .replaceAll(RegExp(r'(?<=[a-zA-Z])\.(?=\s|$)'), ' ')
    .split(RegExp(r'\s+'))
    .where((t) => t.isNotEmpty)
    .toList();

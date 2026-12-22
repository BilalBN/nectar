// Payment reminders: what to say, and when, for what's due soon.
import 'book.dart';
import 'money.dart';

/// One notification to show at [at] (local time).
class PaymentReminder {
  PaymentReminder(this.id, this.at, this.title, this.body);

  /// Stable for the same payment and day, so rescheduling replaces it.
  final int id;
  final DateTime at;
  final String title;
  final String body;
}

/// Reminders for what's due in the next [days]: the day before and on the
/// day, at [hour] o'clock. Only ones still to come after [now]; at most
/// [max] (Android keeps a limited number scheduled).
List<PaymentReminder> paymentReminders(
  NectarBook b,
  DateTime now, {
  int days = 35,
  int hour = 9,
  int max = 40,
}) {
  final out = <PaymentReminder>[];
  for (final d in b.dueSoon(now, days: days)) {
    final due = DateTime(d.date.year, d.date.month, d.date.day, hour);
    final from = d.accountId == null ? null : b.account(d.accountId!)?.name;
    final amount = d.amount > 0 ? formatInr(d.amount) : null;
    final key =
        '${d.recurringId ?? d.accountId ?? d.title}|'
        '${d.date.year}-${d.date.month}-${d.date.day}';
    for (final (at, word, tag) in [
      (due.subtract(const Duration(days: 1)), 'tomorrow', 'b'),
      (due, 'today', 'd'),
    ]) {
      if (!at.isAfter(now)) continue;
      out.add(
        PaymentReminder(
          _id('$key|$tag'),
          at,
          '${d.title} due $word',
          [
            ?amount,
            if (from != null && !d.isCard) 'from $from',
            if (d.isCard) 'card bill',
          ].join(' · '),
        ),
      );
    }
  }
  out.sort((x, y) => x.at.compareTo(y.at));
  return out.take(max).toList();
}

/// A small positive id that stays the same for the same text.
int _id(String s) {
  var h = 0x811c9dc5;
  for (final c in s.codeUnits) {
    h = ((h ^ c) * 0x01000193) & 0x7fffffff;
  }
  return h;
}

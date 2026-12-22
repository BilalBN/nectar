import 'package:material_ui/material_ui.dart';
import 'package:nectar_core/nectar_core.dart';

import 'theme.dart';

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];
const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _monthsLong = [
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

/// "26 Nov"
String shortDate(DateTime d) => '${d.day} ${_months[d.month - 1]}';

/// "Thu, 26 Nov"
String dayDate(DateTime d) => '${_weekdays[d.weekday - 1]}, ${shortDate(d)}';

/// "26 Nov 2026"
String fullDate(DateTime d) => '${shortDate(d)} ${d.year}';

/// "19 Dec, 9:05 am"
String dayTime(DateTime d) {
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  return '${shortDate(d)}, $h:${d.minute.toString().padLeft(2, '0')} '
      '${d.hour < 12 ? 'am' : 'pm'}';
}

/// "November 2026"
String monthTitle(int year, int month) => '${_monthsLong[month - 1]} $year';

/// "in 4 days", "today", "tomorrow", "2 days ago"
String relativeDays(DateTime date, DateTime today) {
  final n = dateOnly(date).difference(dateOnly(today)).inDays;
  if (n == 0) return 'today';
  if (n == 1) return 'tomorrow';
  if (n == -1) return 'yesterday';
  return n > 0 ? 'in $n days' : '${-n} days ago';
}

/// Money without paise for big totals: ₹3,66,764.
String money(Paise p) => formatInr((p / 100).round() * 100);

/// Money with paise when there are any: ₹369, ₹19.55.
String moneyExact(Paise p) => formatInr(p);

/// Short form for tight tiles: ₹20.5 L, ₹1.2 Cr.
String moneyShort(Paise p) {
  final r = p.abs() / 100;
  final sign = p < 0 ? '-' : '';
  if (r >= 10000000) return '$sign₹${(r / 10000000).toStringAsFixed(1)} Cr';
  if (r >= 100000) return '$sign₹${(r / 100000).toStringAsFixed(1)} L';
  return money(p);
}

/// Plain number for an input field: 21600 or 19.55.
String amountInput(Paise p) =>
    p % 100 == 0 ? '${p ~/ 100}' : (p / 100).toStringAsFixed(2);

/// 1st, 2nd, 3rd, 13th, 23rd
String ordinal(int n) {
  if (n % 100 >= 11 && n % 100 <= 13) return '${n}th';
  return switch (n % 10) {
    1 => '${n}st',
    2 => '${n}nd',
    3 => '${n}rd',
    _ => '${n}th',
  };
}

/// A bank or wallet balance: green when there's money, red when overdrawn,
/// grey at zero.
Color balanceColor(Paise p) => p > 0
    ? NColors.accent
    : p < 0
    ? NColors.danger
    : NColors.muted;

/// A card: amber while you owe, grey when clear, green when it's in credit.
Color owedColor(Paise owed) => owed > 0
    ? NColors.warn
    : owed < 0
    ? NColors.accent
    : NColors.muted;

/// "₹8,376 owed", "Nothing owed", "₹93 in credit".
String owedText(Paise owed, {bool exact = false}) {
  final f = exact ? moneyExact : money;
  if (owed == 0) return 'Nothing owed';
  if (owed < 0) return '${f(-owed)} in credit';
  return '${f(owed)} owed';
}

/// Money is stored as whole paise (int) so sums never drift.
typedef Paise = int;

Paise rupeesToPaise(num rupees) => (rupees * 100).round();

double paiseToRupees(Paise p) => p / 100;

/// Formats paise in Indian grouping: 437027.2 rupees -> "₹4,37,027.20".
/// Whole-rupee amounts drop the decimals unless [alwaysDecimals] is set.
String formatInr(Paise p, {bool symbol = true, bool alwaysDecimals = false}) {
  final negative = p < 0;
  final abs = p.abs();
  final rupees = abs ~/ 100;
  final paise = abs % 100;
  final digits = rupees.toString();
  String grouped;
  if (digits.length <= 3) {
    grouped = digits;
  } else {
    final last3 = digits.substring(digits.length - 3);
    var rest = digits.substring(0, digits.length - 3);
    final parts = <String>[];
    while (rest.length > 2) {
      parts.insert(0, rest.substring(rest.length - 2));
      rest = rest.substring(0, rest.length - 2);
    }
    if (rest.isNotEmpty) parts.insert(0, rest);
    grouped = '${parts.join(',')},$last3';
  }
  final decimals = (paise != 0 || alwaysDecimals)
      ? '.${paise.toString().padLeft(2, '0')}'
      : '';
  return '${negative ? '−' : ''}${symbol ? '₹' : ''}$grouped$decimals';
}

final _amountToken = RegExp(
  r'^(?:₹|rs\.?|inr)?\s*(\d[\d,]*(?:\.\d+)?)\s*(k|l|lakh|lakhs|lac|lacs|cr|crore)?$',
  caseSensitive: false,
);

/// Parses a single amount token such as "13k", "21,600", "₹1.5L", "rs.450".
/// Returns null when the token is not an amount.
Paise? parseAmountToken(String token) {
  final m = _amountToken.firstMatch(token.trim());
  if (m == null) return null;
  final number = double.tryParse(m.group(1)!.replaceAll(',', ''));
  if (number == null) return null;
  final unit = (m.group(2) ?? '').toLowerCase();
  var multiplier = 1.0;
  if (unit == 'k') multiplier = 1000;
  if (unit == 'l' || unit.startsWith('lakh') || unit.startsWith('lac')) {
    multiplier = 100000;
  }
  if (unit == 'cr' || unit == 'crore') multiplier = 10000000;
  return rupeesToPaise(number * multiplier);
}

/// Evaluates simple arithmetic such as "240+390" or "=824.8+148.46".
/// Only numbers, + - * / and brackets are allowed; anything else gives null.
num? evaluateArithmetic(String input) {
  var s = input.trim();
  if (s.startsWith('=')) s = s.substring(1);
  s = s.replaceAll(',', '').replaceAll(' ', '');
  if (s.isEmpty || !RegExp(r'^[0-9.+\-*/()]+$').hasMatch(s)) return null;
  var i = 0;
  late num Function() expr;
  num? factor() {
    if (i < s.length && s[i] == '-') {
      i++;
      final f = factor();
      return f == null ? null : -f;
    }
    if (i < s.length && s[i] == '(') {
      i++;
      final v = expr();
      if (i >= s.length || s[i] != ')') throw const FormatException();
      i++;
      return v;
    }
    final start = i;
    while (i < s.length && RegExp(r'[0-9.]').hasMatch(s[i])) {
      i++;
    }
    return num.tryParse(s.substring(start, i));
  }

  num term() {
    var v = factor() ?? (throw const FormatException());
    while (i < s.length && (s[i] == '*' || s[i] == '/')) {
      final op = s[i++];
      final r = factor() ?? (throw const FormatException());
      v = op == '*' ? v * r : v / r;
    }
    return v;
  }

  expr = () {
    var v = term();
    while (i < s.length && (s[i] == '+' || s[i] == '-')) {
      final op = s[i++];
      final r = term();
      v = op == '+' ? v + r : v - r;
    }
    return v;
  };

  try {
    final v = expr();
    if (i != s.length || v.isNaN || v.isInfinite) return null;
    return v;
  } on FormatException {
    return null;
  }
}

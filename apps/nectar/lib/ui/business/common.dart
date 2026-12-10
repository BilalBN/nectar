import 'package:material_ui/material_ui.dart';
import 'package:nectar_core/nectar_core.dart';

import '../format.dart';
import '../theme.dart';
import '../widgets.dart';

/// 0.18 -> "18%", 0.1515 -> "15.2%".
String pct(double v) {
  final p = v * 100;
  return p == p.roundToDouble() ? '${p.round()}%' : '${p.toStringAsFixed(1)}%';
}

/// "18" or "18%" -> 0.18.
double? readPct(String s) {
  final t = s.replaceAll('%', '').trim();
  if (t.isEmpty) return null;
  final v = double.tryParse(t);
  return v == null ? null : v / 100;
}

String pctInput(double? v) {
  if (v == null) return '';
  final p = v * 100;
  return p == p.roundToDouble() ? '${p.round()}' : p.toStringAsFixed(2);
}

/// "1.5L", "21,600", "=240+390" -> paise.
Paise? readMoney(String s) {
  final t = s.trim();
  if (t.isEmpty) return null;
  final a = parseAmountToken(t);
  if (a != null) return a;
  final n = evaluateArithmetic(t);
  return n == null ? null : rupeesToPaise(n);
}

Widget projectStatusChip(ProjectStatus s) => switch (s) {
  ProjectStatus.confirmed || ProjectStatus.inProgress => Chip2.good(s.label),
  ProjectStatus.completed || ProjectStatus.delivered => Chip2.info(s.label),
  ProjectStatus.lead || ProjectStatus.onHold => Chip2.warn(s.label),
  ProjectStatus.cancelled => Chip2.quiet(s.label),
};

Widget payStatusChip(ClientPayStatus s) => switch (s) {
  ClientPayStatus.fullyPaid => Chip2.good(s.label),
  ClientPayStatus.partlyPaid => Chip2.info(s.label),
  ClientPayStatus.awaiting => Chip2.warn(s.label),
  ClientPayStatus.noPrice => Chip2.quiet(s.label),
};

Widget lineStatusChip(LineStatus s) => switch (s) {
  LineStatus.approved => Chip2.good(s.label),
  LineStatus.quoted => Chip2.warn(s.label),
  LineStatus.deferred => Chip2.info(s.label),
  LineStatus.dropped => Chip2.quiet(s.label),
};

/// A plain table: headings, then rows. Numbers line up on the right.
/// Scrolls sideways when it doesn't fit.
class BizTable extends StatelessWidget {
  const BizTable({
    super.key,
    required this.columns,
    required this.rows,
    this.numeric = const {},
    this.onTap,
    this.total,
    this.flex,
  });

  final List<String> columns;
  final List<List<Widget>> rows;

  /// Column indexes holding numbers.
  final Set<int> numeric;
  final ValueChanged<int>? onTap;
  final List<Widget>? total;

  /// Relative widths; the first column gets the most by default.
  final List<int>? flex;

  @override
  Widget build(BuildContext context) {
    final widths = flex ?? [3, for (var i = 1; i < columns.length; i++) 2];
    Widget row(List<Widget> cells, {bool head = false, VoidCallback? tap}) {
      final r = Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        child: Row(
          children: [
            for (var i = 0; i < cells.length; i++)
              Expanded(
                flex: widths[i],
                child: Align(
                  alignment: numeric.contains(i)
                      ? Alignment.centerRight
                      : Alignment.centerLeft,
                  child: DefaultTextStyle.merge(
                    style: head
                        ? const TextStyle(
                            fontSize: 12,
                            color: NColors.muted,
                            fontWeight: FontWeight.w600,
                          )
                        : const TextStyle(fontSize: 13),
                    child: cells[i],
                  ),
                ),
              ),
          ],
        ),
      );
      return tap == null ? r : InkWell(onTap: tap, child: r);
    }

    final minWidth = columns.length * 110.0;
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        row([for (final c in columns) Text(c)], head: true),
        const Divider(height: 1),
        for (var i = 0; i < rows.length; i++) ...[
          row(rows[i], tap: onTap == null ? null : () => onTap!(i)),
          if (i < rows.length - 1)
            const Divider(height: 1, color: NColors.rule),
        ],
        if (total != null) ...[
          const Divider(height: 1),
          DefaultTextStyle.merge(
            style: const TextStyle(fontWeight: FontWeight.w700),
            child: row(total!),
          ),
        ],
      ],
    );
    return LayoutBuilder(
      builder: (context, c) => c.maxWidth >= minWidth
          ? body
          : SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SizedBox(width: minWidth, child: body),
            ),
    );
  }
}

/// Text that shows money, red when negative.
class MoneyText extends StatelessWidget {
  const MoneyText(
    this.value, {
    super.key,
    this.exact = false,
    this.bold = false,
  });
  final Paise value;
  final bool exact;
  final bool bold;

  @override
  Widget build(BuildContext context) => Text(
    exact ? moneyExact(value) : money(value),
    style: TextStyle(
      color: value < 0 ? NColors.danger : null,
      fontWeight: bold ? FontWeight.w700 : null,
      fontFeatures: const [FontFeature.tabularFigures()],
    ),
  );
}

/// Label and value on one line, for small summaries.
class KeyValue extends StatelessWidget {
  const KeyValue(this.label, this.value, {super.key, this.strong = false});
  final String label;
  final Widget value;
  final bool strong;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              color: strong ? NColors.ink : NColors.muted,
              fontWeight: strong ? FontWeight.w600 : null,
            ),
          ),
        ),
        DefaultTextStyle.merge(
          style: TextStyle(
            fontSize: 13,
            fontWeight: strong ? FontWeight.w700 : FontWeight.w500,
          ),
          child: value,
        ),
      ],
    ),
  );
}

/// Tiles in a responsive grid, like the personal home page.
class TileGrid extends StatelessWidget {
  const TileGrid({super.key, required this.tiles});
  final List<Widget> tiles;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final cols = c.maxWidth > 900 ? 4 : 2;
      const gap = 12.0;
      final w = (c.maxWidth - gap * (cols - 1)) / cols;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [for (final t in tiles) SizedBox(width: w, child: t)],
      );
    },
  );
}

/// Two panels side by side on the Mac, stacked on a phone.
class TwoUp extends StatelessWidget {
  const TwoUp(this.left, this.right, {super.key, this.sameHeight = false});
  final Widget left, right;

  /// Side by side, both boxes as tall as the taller one.
  final bool sameHeight;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      if (c.maxWidth <= 900) {
        return Column(children: [left, const SizedBox(height: 16), right]);
      }
      final row = Row(
        crossAxisAlignment: sameHeight
            ? CrossAxisAlignment.stretch
            : CrossAxisAlignment.start,
        children: [
          Expanded(child: left),
          const SizedBox(width: 16),
          Expanded(child: right),
        ],
      );
      return sameHeight ? IntrinsicHeight(child: row) : row;
    },
  );
}

Text muted(String s, {double size = 12}) => Text(
  s,
  style: TextStyle(fontSize: size, color: NColors.muted),
);

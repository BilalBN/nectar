import 'package:material_ui/material_ui.dart';
import 'package:nectar_core/nectar_core.dart';

import '../state/app_state.dart';
import 'charts.dart';
import 'entries_sheet.dart';
import 'format.dart';
import 'theme.dart';
import 'widgets.dart';

enum SpendPeriod { thisMonth, lastMonth, threeMonths }

enum SpendScope { personal, business, all }

/// Where the money went: a ring chart by category with the list beside it.
/// Tap a slice or a row to see its entries.
class SpendingPanel extends StatefulWidget {
  const SpendingPanel({super.key, required this.state});
  final AppState state;

  @override
  State<SpendingPanel> createState() => _SpendingPanelState();
}

class _SpendingPanelState extends State<SpendingPanel> {
  var period = SpendPeriod.thisMonth;
  var scope = SpendScope.personal;
  int? selected;

  (DateTime, DateTime) range(DateTime today) => switch (period) {
    SpendPeriod.thisMonth => (
      DateTime.utc(today.year, today.month),
      DateTime.utc(today.year, today.month + 1, 0),
    ),
    SpendPeriod.lastMonth => (
      DateTime.utc(today.year, today.month - 1),
      DateTime.utc(today.year, today.month, 0),
    ),
    SpendPeriod.threeMonths => (
      DateTime.utc(today.year, today.month - 2),
      DateTime.utc(today.year, today.month + 1, 0),
    ),
  };

  bool _include(String? entity) {
    final personal = entity == null || normalizeName(entity) == 'personal';
    return switch (scope) {
      SpendScope.personal => personal,
      SpendScope.business => !personal,
      SpendScope.all => true,
    };
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final b = s.book!;
    final (from, to) = range(s.today);
    final rows = spendByCategory(b, from, to, include: _include);
    final total = rows.fold<Paise>(0, (t, r) => t + r.amount);
    // Eight biggest, the rest together.
    final top = rows.take(8).toList();
    final rest = rows.skip(8).fold<Paise>(0, (t, r) => t + r.amount);
    final slices = [
      for (final r in top) (r.category, r.amount, r.count),
      if (rest > 0)
        ('Other', rest, rows.skip(8).fold(0, (t, r) => t + r.count)),
    ];
    final narrow = isNarrow(context);

    void open(int i) {
      final cat = slices[i].$1;
      final cats = cat == 'Other'
          ? {for (final r in rows.skip(8)) r.category}
          : {cat};
      final list = [
        for (final t in b.txns)
          if (isSpending(t) &&
              cats.contains(t.category ?? 'Uncategorised') &&
              _include(t.entity) &&
              !dateOnly(t.date).isBefore(from) &&
              !dateOnly(t.date).isAfter(to))
            t,
      ];
      showEntries(context, s, title: cat, txns: list, canMove: !narrow);
    }

    final chart = DonutChart(
      values: [for (final x in slices) x.$2.toDouble()],
      size: narrow ? 170 : 190,
      selected: selected,
      onTap: (i) {
        setState(() => selected = i);
        open(i);
      },
      center: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            money(total),
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
          const Text(
            'spent',
            style: TextStyle(fontSize: 12, color: NColors.muted),
          ),
        ],
      ),
    );

    final legend = Column(
      children: [
        if (slices.isEmpty) const EmptyNote('No spending in this period.'),
        for (var i = 0; i < slices.length; i++)
          InkWell(
            key: Key('spend-${slices[i].$1}'),
            onTap: () {
              setState(() => selected = i);
              open(i);
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: sliceColor(i),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          slices[i].$1,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 13),
                        ),
                        const SizedBox(height: 3),
                        ShareBar(
                          fraction: total == 0 ? 0 : slices[i].$2 / total,
                          color: sliceColor(i),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  SizedBox(
                    width: 96,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          money(slices[i].$2),
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          '${total == 0 ? 0 : (slices[i].$2 * 100 / total).round()}% · ${slices[i].$3}',
                          style: const TextStyle(
                            fontSize: 11,
                            color: NColors.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );

    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionTitle(
            'Where the money went',
            trailing: TextButton(
              onPressed: () => s.go(Section.categories),
              child: const Text('Categories'),
            ),
          ),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final (p, label) in [
                (SpendPeriod.thisMonth, 'This month'),
                (SpendPeriod.lastMonth, 'Last month'),
                (SpendPeriod.threeMonths, '3 months'),
              ])
                ChoiceChip(
                  label: Text(label),
                  selected: period == p,
                  onSelected: (_) => setState(() {
                    period = p;
                    selected = null;
                  }),
                ),
              const SizedBox(width: 8),
              for (final (sc, label) in [
                (SpendScope.personal, 'Personal'),
                (SpendScope.business, 'Business'),
                (SpendScope.all, 'All'),
              ])
                ChoiceChip(
                  label: Text(label),
                  selected: scope == sc,
                  onSelected: (_) => setState(() {
                    scope = sc;
                    selected = null;
                  }),
                ),
            ],
          ),
          const SizedBox(height: 14),
          if (narrow)
            Column(children: [chart, const SizedBox(height: 12), legend])
          else
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                chart,
                const SizedBox(width: 28),
                Expanded(child: legend),
              ],
            ),
        ],
      ),
    );
  }
}

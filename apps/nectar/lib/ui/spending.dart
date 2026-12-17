import 'package:material_ui/material_ui.dart';
import 'package:nectar_core/nectar_core.dart';

import '../state/app_state.dart';
import 'charts.dart';
import 'entries_sheet.dart';
import 'format.dart';
import 'theme.dart';
import 'widgets.dart';

/// A stretch of time to look at: preset or picked.
class SpendRange {
  const SpendRange(this.label, this.from, this.to, {this.id});
  final String label;
  final DateTime from, to;

  /// Set for presets so they stay selected as days pass.
  final String? id;

  static DateTime _m(int y, int m) => DateTime.utc(y, m);
  static DateTime _end(int y, int m) => DateTime.utc(y, m + 1, 0);

  /// Financial year (April to March) that [d] falls in starts this year.
  static int fyStart(DateTime d) => d.month >= 4 ? d.year : d.year - 1;

  static List<SpendRange> presets(DateTime today, DateTime start) {
    final y = today.year, m = today.month;
    final fy = fyStart(today);
    return [
      SpendRange('This month', _m(y, m), _end(y, m), id: 'm0'),
      SpendRange('Last month', _m(y, m - 1), _end(y, m - 1), id: 'm1'),
      SpendRange('Last 3 months', _m(y, m - 2), _end(y, m), id: 'm3'),
      SpendRange('Last 6 months', _m(y, m - 5), _end(y, m), id: 'm6'),
      SpendRange('Last 12 months', _m(y, m - 11), _end(y, m), id: 'm12'),
      SpendRange(
        'This financial year',
        DateTime.utc(fy, 4),
        DateTime.utc(fy + 1, 3, 31),
        id: 'fy0',
      ),
      SpendRange(
        'Last financial year',
        DateTime.utc(fy - 1, 4),
        DateTime.utc(fy, 3, 31),
        id: 'fy1',
      ),
      SpendRange('Since I started', dateOnly(start), _end(y, m), id: 'all'),
    ];
  }
}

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
  /// A preset id, or null with [custom] set.
  String? periodId = 'm0';
  SpendRange? custom;
  var scope = SpendScope.personal;

  /// Investments (SIPs) shown as their own slice; off: spending only.
  var investments = true;

  /// Show loan payoffs and entries switched out of monthly spend too.
  var oneOffs = false;
  int? selected;
  var showAll = false;

  SpendRange current(DateTime today) {
    if (custom != null) return custom!;
    final all = SpendRange.presets(today, widget.state.book!.startDate);
    return all.firstWhere((r) => r.id == periodId, orElse: () => all.first);
  }

  (DateTime, DateTime) range(DateTime today) {
    final r = current(today);
    return (r.from, r.to);
  }

  void _set(String? id, [SpendRange? c]) => setState(() {
    periodId = id;
    custom = c;
    selected = null;
  });

  Widget _menuChip({
    Key? key,
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) => OutlinedButton(
    key: key,
    onPressed: onTap,
    style: OutlinedButton.styleFrom(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      visualDensity: VisualDensity.compact,
      foregroundColor: NColors.ink,
      side: BorderSide(color: NColors.border),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 16, color: NColors.accent),
        const SizedBox(width: 6),
        Flexible(child: Text(label, overflow: TextOverflow.ellipsis)),
        const Icon(Icons.arrow_drop_down, size: 18),
      ],
    ),
  );

  Future<void> _pickMonth() async {
    final s = widget.state;
    final start = s.book!.startDate;
    final months = <DateTime>[
      for (
        var d = DateTime.utc(s.today.year, s.today.month);
        !d.isBefore(DateTime.utc(start.year, start.month));
        d = DateTime.utc(d.year, d.month - 1)
      )
        d,
    ];
    final picked = await showDialog<DateTime>(
      context: context,
      builder: (c) => SimpleDialog(
        title: const Text('Pick a month'),
        children: [
          SizedBox(
            width: 320,
            height: 360,
            child: ListView(
              children: [
                for (final m in months)
                  ListTile(
                    title: Text(monthTitle(m.year, m.month)),
                    onTap: () => Navigator.pop(c, m),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
    if (picked == null) return;
    _set(
      null,
      SpendRange(
        monthTitle(picked.year, picked.month),
        picked,
        DateTime.utc(picked.year, picked.month + 1, 0),
      ),
    );
  }

  Future<void> _pickDates() async {
    final s = widget.state;
    final r = current(s.today);
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime(s.today.year + 1, 12, 31),
      initialDateRange: DateTimeRange(start: r.from, end: r.to),
    );
    if (picked == null) return;
    final f = dateOnly(picked.start), t = dateOnly(picked.end);
    _set(null, SpendRange('${shortDate(f)} to ${shortDate(t)}', f, t));
  }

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
    final all = spendByCategory(
      b,
      from,
      to,
      include: _include,
      withInvestments: investments,
      withLeftOut: oneOffs,
    );
    final leftOut = leftOutOfSpend(
      b,
      from,
      to,
      include: _include,
      withInvestments: investments,
    );
    final leftTotal = leftOut.fold<Paise>(
      0,
      (t, x) => t + (x.type == TxnType.refund ? -x.amount : x.amount),
    );
    final counts = inSpendChecker(b);
    final invest = all
        .where((r) => r.category == investmentCategory)
        .firstOrNull;
    final rows = [
      for (final r in all)
        if (r.category != investmentCategory) r,
    ];
    final spent = rows.fold<Paise>(0, (t, r) => t + r.amount);
    final invested = invest?.amount ?? 0;
    final total = spent + invested;
    // Eight biggest, the rest together; investments last, on their own.
    final top = rows.take(8).toList();
    final rest = rows.skip(8).fold<Paise>(0, (t, r) => t + r.amount);
    final slices = [
      for (final r in top) (r.category, r.amount, r.count),
      if (rest > 0)
        ('Other', rest, rows.skip(8).fold(0, (t, r) => t + r.count)),
      if (invest != null) (invest.category, invest.amount, invest.count),
    ];
    Color colorOf(int i) =>
        slices[i].$1 == investmentCategory ? investColor : sliceColor(i);
    final narrow = isNarrow(context);
    final extraChips = [
      FilterChip(
        key: const Key('spendInvestments'),
        avatar: Icon(Icons.trending_up, size: 16, color: investColor),
        label: const Text('Investments'),
        selected: investments,
        showCheckmark: false,
        onSelected: (v) => setState(() {
          investments = v;
          selected = null;
        }),
      ),
      if (leftOut.isNotEmpty || oneOffs)
        FilterChip(
          key: const Key('spendOneOffs'),
          avatar: Icon(Icons.call_split, size: 16, color: NColors.muted),
          label: const Text('Loan payoffs'),
          tooltip: 'Show loan payoffs and entries left out of monthly spend',
          selected: oneOffs,
          showCheckmark: false,
          onSelected: (v) => setState(() {
            oneOffs = v;
            selected = null;
          }),
        ),
    ];

    void open(int i) {
      final cat = slices[i].$1;
      final cats = cat == 'Other'
          ? {for (final r in rows.skip(8)) r.category}
          : {cat};
      final list = [
        for (final t in b.txns)
          if ((isSpending(t) || (investments && isInvesting(t))) &&
              (oneOffs || counts(t)) &&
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
      colors: [for (var i = 0; i < slices.length; i++) colorOf(i)],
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
          Text(
            invested > 0 ? 'total out' : 'spent',
            style: TextStyle(fontSize: 12, color: NColors.muted),
          ),
        ],
      ),
    );

    // A phone shows the five biggest until you ask for the rest.
    final listed = narrow && !showAll ? slices.take(5).length : slices.length;
    final legend = Column(
      children: [
        if (slices.isEmpty) const EmptyNote('No spending in this period.'),
        for (var i = 0; i < listed; i++)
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
                      color: colorOf(i),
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
                          color: colorOf(i),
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
                          style: TextStyle(fontSize: 11, color: NColors.muted),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (listed < slices.length)
          TextButton(
            key: const Key('spendShowAll'),
            onPressed: () => setState(() => showAll = true),
            child: Text('Show all ${slices.length}'),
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
          if (narrow)
            // Phone: two compact menus instead of three rows of chips.
            Row(
              children: [
                Flexible(
                  child: MenuAnchor(
                    menuChildren: [
                      for (final r in SpendRange.presets(s.today, b.startDate))
                        MenuItemButton(
                          onPressed: () => _set(r.id),
                          child: Text(r.label),
                        ),
                      const Divider(height: 1),
                      MenuItemButton(
                        onPressed: _pickMonth,
                        child: const Text('Pick a month...'),
                      ),
                      MenuItemButton(
                        onPressed: _pickDates,
                        child: const Text('Pick dates...'),
                      ),
                    ],
                    builder: (context, c, _) => _menuChip(
                      key: const Key('periodMenu'),
                      icon: Icons.calendar_today_outlined,
                      label: current(s.today).label,
                      onTap: () => c.isOpen ? c.close() : c.open(),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                MenuAnchor(
                  menuChildren: [
                    for (final (sc, label) in const [
                      (SpendScope.personal, 'Personal'),
                      (SpendScope.business, 'Business'),
                      (SpendScope.all, 'All'),
                    ])
                      MenuItemButton(
                        onPressed: () => setState(() {
                          scope = sc;
                          selected = null;
                        }),
                        child: Text(label),
                      ),
                  ],
                  builder: (context, c, _) => _menuChip(
                    key: const Key('scopeMenu'),
                    icon: Icons.filter_list,
                    label: switch (scope) {
                      SpendScope.personal => 'Personal',
                      SpendScope.business => 'Business',
                      SpendScope.all => 'All',
                    },
                    onTap: () => c.isOpen ? c.close() : c.open(),
                  ),
                ),
              ],
            )
          else
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final (id, label) in const [
                  ('m0', 'This month'),
                  ('m1', 'Last month'),
                ])
                  ChoiceChip(
                    label: Text(label),
                    selected: custom == null && periodId == id,
                    onSelected: (_) => _set(id),
                  ),
                MenuAnchor(
                  menuChildren: [
                    for (final r in SpendRange.presets(
                      s.today,
                      b.startDate,
                    ).skip(2))
                      MenuItemButton(
                        onPressed: () => _set(r.id),
                        child: Text(r.label),
                      ),
                    const Divider(height: 1),
                    MenuItemButton(
                      leadingIcon: const Icon(Icons.calendar_month, size: 18),
                      onPressed: _pickMonth,
                      child: const Text('Pick a month...'),
                    ),
                    MenuItemButton(
                      leadingIcon: const Icon(Icons.date_range, size: 18),
                      onPressed: _pickDates,
                      child: const Text('Pick dates...'),
                    ),
                  ],
                  builder: (context, c, _) {
                    final other =
                        custom != null || !{'m0', 'm1'}.contains(periodId);
                    return ChoiceChip(
                      key: const Key('morePeriods'),
                      label: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(other ? current(s.today).label : 'More'),
                          const Icon(Icons.arrow_drop_down, size: 18),
                        ],
                      ),
                      selected: other,
                      onSelected: (_) => c.isOpen ? c.close() : c.open(),
                    );
                  },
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
                const SizedBox(width: 8),
                ...extraChips,
              ],
            ),
          if (narrow) ...[
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerLeft,
              child: Wrap(spacing: 8, runSpacing: 6, children: extraChips),
            ),
          ],
          const SizedBox(height: 8),
          Text(
            '${fullDate(from)} to ${fullDate(to)}',
            style: TextStyle(fontSize: 12, color: NColors.muted),
          ),
          if (total > 0) ...[
            const SizedBox(height: 4),
            Text.rich(
              key: const Key('totalOut'),
              TextSpan(
                children: [
                  TextSpan(
                    text: 'Total out ${money(total)}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  TextSpan(
                    text: investments
                        ? ' = ${money(spent)} spent + ${money(invested)} invested'
                        : ' (investments hidden)',
                  ),
                ],
              ),
              style: const TextStyle(fontSize: 13),
            ),
          ],
          if (leftOut.isNotEmpty) ...[
            const SizedBox(height: 2),
            InkWell(
              key: const Key('leftOutLine'),
              onTap: () => showEntries(
                context,
                s,
                title: 'Left out of monthly spend',
                txns: leftOut,
                canMove: !narrow,
              ),
              child: Text(
                oneOffs
                    ? 'Includes ${money(leftTotal)} of loan payoffs and one-offs'
                    : '${money(leftTotal)} left out: loan payoffs and one-offs '
                          '(${leftOut.length} ${leftOut.length == 1 ? 'entry' : 'entries'})',
                style: TextStyle(
                  fontSize: 12,
                  color: NColors.muted,
                  decoration: TextDecoration.underline,
                  decorationColor: NColors.border,
                ),
              ),
            ),
          ],
          const SizedBox(height: 10),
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

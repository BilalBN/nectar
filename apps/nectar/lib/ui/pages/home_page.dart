import 'package:material_ui/material_ui.dart';
import 'package:nectar_core/nectar_core.dart';

import '../../state/app_state.dart';
import '../../platform/claims_pdf.dart';
import '../business/area.dart';
import '../entry_editor.dart';
import '../form_sheet.dart';
import '../format.dart';
import '../info.dart';
import '../spending.dart';
import '../theme.dart';
import '../statements_inbox.dart';
import '../txn_row.dart';
import '../widgets.dart';

/// Everything Home can show. You choose which, and in what order, in
/// Settings (or the Customise button on Home). Saved on this device.
const homeItems = <(String, String)>[
  ('money', 'Money held'),
  ('cards', 'Card outstanding'),
  ('spend', 'Personal spend this month'),
  ('owed', 'Dues, after settling'),
  ('spentAll', 'Spent this month, everything'),
  ('income', 'Came in this month'),
  ('claims', 'Claims to come back, with PDF'),
  ('due', 'Due soon, total'),
  ('companies', 'Company spend this month'),
  ('spending', 'Spending by category (chart)'),
  ('dueList', 'Due in the next 10 days (list)'),
  ('recent', 'Recent entries'),
];

const _tileIds = {
  'money',
  'cards',
  'spend',
  'owed',
  'spentAll',
  'income',
  'claims',
  'due',
};

class HomePage extends StatelessWidget {
  const HomePage({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final book = state.book!;
    final l = state.ledger;
    final today = state.today;
    final narrow = isNarrow(context);
    final month = l.month(today.year, today.month);
    final due = book.dueSoon(today, days: 10);
    // Newest first; same-day entries: the one added last shows first.
    final order = {
      for (var i = 0; i < book.txns.length; i++) book.txns[i].id: i,
    };
    final recent = [...book.txns]
      ..sort((a, b) {
        final c = b.date.compareTo(a.date);
        return c != 0 ? c : order[b.id]!.compareTo(order[a.id]!);
      });
    final limit = month.limit;
    // Everything leaving your pocket this month: spending and investments.
    final out = totalOut(book, today.year, today.month);
    final monthStart = DateTime.utc(today.year, today.month);
    final lastStart = DateTime.utc(today.year, today.month - 1);
    final lastEnd = DateTime.utc(today.year, today.month, 0);
    Paise spent(DateTime f, DateTime e) =>
        spendByCategory(book, f, e).fold(0, (t, r) => t + r.amount);
    final spentNow = spent(monthStart, today);
    final spentLast = spent(lastStart, lastEnd);
    final claims = claimsByCompany(
      book,
      stages: const {Claim.toClaim, Claim.claimed},
    );
    final toComeBack = claims.fold<Paise>(0, (t, g) => t + g.outstanding);
    final dueTotal = due.fold<Paise>(0, (t, d) => t + d.amount);
    final small = TextStyle(fontSize: 12, color: NColors.muted);

    _Num? tile(String id) => switch (id) {
      'money' => _Num(
        label: 'Money held',
        value: money(l.moneyHeld),
        amount: l.moneyHeld,
        footnote: Text(
          '${book.accounts.where((a) => !a.isCard && !a.archived).length} '
          'banks, wallets, cash',
        ),
        onTap: () => state.go(Section.accounts),
      ),
      'cards' => _Num(
        label: 'Card outstanding',
        value: money(l.cardOutstanding),
        amount: l.cardOutstanding,
        footnote: Text(
          '${book.accounts.where((a) => a.isCard && !a.archived).length} cards',
        ),
        onTap: () => state.go(Section.cards),
      ),
      'spend' => _Num(
        key: const Key('totalOutTile'),
        label: 'Total out this month',
        value: money(out.spent + out.invested),
        amount: out.spent + out.invested,
        info:
            '${money(out.spent)} spent + ${money(out.invested)} invested. '
            'Money moved between your own accounts, like paying a card '
            'bill, isn\'t counted twice.'
            '${out.leftOut > 0 ? ' Left out: ${money(out.leftOut)} of loan payoffs and one-offs.' : ''}',
        footnote: limit == null || limit == 0
            ? Text('${moneyShort(out.invested)} of it invested')
            : SizedBox(
                height: 14,
                child: Row(
                  children: [
                    Expanded(
                      child: LimitBar(
                        fraction: (out.spent + out.invested) / limit,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text('of ${moneyShort(limit)}', style: small),
                  ],
                ),
              ),
        onTap: () => state.go(Section.categories),
      ),
      'owed' => _Num(
        label: 'After settling dues',
        value: money((l.othersOweMe - l.iOweOthers).abs()),
        amount: (l.othersOweMe - l.iOweOthers).abs(),
        warn: l.othersOweMe < l.iOweOthers,
        footnote: Text(
          '${l.othersOweMe >= l.iOweOthers ? 'In your favour' : 'You owe more'}'
          ' · owed ${moneyShort(l.othersOweMe)} · owe ${moneyShort(l.iOweOthers)}',
        ),
        onTap: () => state.go(Section.dues),
      ),
      'spentAll' => _Num(
        label: 'Spent, everything',
        value: money(spentNow),
        amount: spentNow,
        footnote: Text('Last month ${money(spentLast)}'),
        onTap: () => state.go(Section.categories),
      ),
      'income' => _Num(
        label: 'Came in',
        value: money(month.income),
        amount: month.income,
        footnote: Text(
          month.invested > 0
              ? 'Invested ${money(month.invested)}'
              : 'Nothing invested yet',
        ),
        onTap: () => state.go(Section.ledger),
      ),
      'claims' => _Num(
        key: const Key('claimsTile'),
        label: 'Claims due back',
        value: money(toComeBack),
        amount: toComeBack,
        footnote: Text(
          claims.isEmpty
              ? 'Nothing to claim'
              : claims
                    .take(3)
                    .map((g) => '${g.heading} ${moneyShort(g.outstanding)}')
                    .join(' · '),
        ),
        onTap: () => state.go(Section.claims),
        action: claims.isEmpty
            ? null
            : IconButton(
                key: const Key('homeClaimsPdf'),
                tooltip: 'Export claims as PDF',
                padding: EdgeInsets.zero,
                iconSize: 18,
                constraints: const BoxConstraints(),
                icon: Icon(
                  Icons.picture_as_pdf_outlined,
                  color: NColors.accent,
                ),
                onPressed: () => exportClaimsPdf(
                  context,
                  groups: claims,
                  title: 'Claims',
                  period: 'All dates',
                  state: state,
                ),
              ),
      ),
      'due' => _Num(
        key: const Key('dueTile'),
        label: 'Due in 10 days',
        value: money(dueTotal),
        amount: dueTotal,
        warn: due.any((d) => d.date.difference(today).inDays <= 4),
        footnote: Text(
          due.isEmpty
              ? 'Card bills and regular payments'
              : '${due.length} ${due.length == 1 ? 'payment' : 'payments'}: '
                    '${due.map((d) => d.title).join(', ')}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        // The list, with a button to log each one when it's paid.
        onTap: () => showDialog<void>(
          context: context,
          builder: (c) => Dialog(
            insetPadding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: SingleChildScrollView(
                child: _DueSoon(state: state, items: due, today: today),
              ),
            ),
          ),
        ),
      ),
      _ => null,
    };

    Widget? panel(String id) => switch (id) {
      'companies' => Panel(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Builder(
          builder: (context) {
            final chips = month.entitySpend.isEmpty
                ? Text('None yet', style: small)
                : Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final e in month.entitySpend.entries)
                        Chip2(
                          '${e.key} ${money(e.value)}',
                          fg: entityColors(e.key).$1,
                          bg: entityColors(e.key).$2,
                        ),
                    ],
                  );
            final label = Text('Company spend this month', style: small);
            return narrow
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [label, const SizedBox(height: 8), chips],
                  )
                : Row(
                    children: [
                      label,
                      const SizedBox(width: 12),
                      Expanded(child: chips),
                    ],
                  );
          },
        ),
      ),
      'spending' => SpendingPanel(state: state),
      'dueList' => _DueSoon(state: state, items: due, today: today),
      'recent' => Panel(
        padding: const EdgeInsets.fromLTRB(0, 14, 0, 6),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 160),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: SectionTitle(
                  'Recent',
                  trailing: TextButton(
                    onPressed: () => state.go(Section.ledger),
                    child: const Text('Open ledger'),
                  ),
                ),
              ),
              if (recent.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16),
                  child: EmptyNote(
                    'Nothing logged yet. Type a payment in the box above.',
                  ),
                ),
              for (final t in recent.take(8))
                TxnRow(
                  txn: t,
                  book: book,
                  onTap: () {
                    state.select(t.id);
                    state.go(Section.ledger);
                  },
                ),
            ],
          ),
        ),
      ),
      _ => null,
    };

    final shown = state.homeLayout;
    final nums = [
      for (final id in shown)
        if (_tileIds.contains(id)) ?tile(id),
    ];

    final panels = [
      for (final id in shown)
        if (!_tileIds.contains(id)) id,
    ];

    // Due list and Recent sit side by side on a wide screen when they
    // follow each other.
    final body = <Widget>[];
    for (var i = 0; i < panels.length; i++) {
      final id = panels[i];
      final next = i + 1 < panels.length ? panels[i + 1] : null;
      final pair = {id, next};
      if (pair.containsAll({'dueList', 'recent'})) {
        final a = panel(id)!, b = panel(next!)!;
        body.add(
          LayoutBuilder(
            builder: (context, c) => c.maxWidth < 860
                ? Column(children: [a, const SizedBox(height: 16), b])
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: id == 'dueList' ? 2 : 3, child: a),
                      const SizedBox(width: 16),
                      Expanded(flex: id == 'dueList' ? 3 : 2, child: b),
                    ],
                  ),
          ),
        );
        i++;
      } else if (panel(id) case final w?) {
        body.add(w);
      }
    }

    return ListView(
      padding: EdgeInsets.all(isNarrow(context) ? 16 : 24),
      children: [
        if (narrow) ...[ModeSwitch(state: state), const SizedBox(height: 14)],
        PageHeader(
          monthTitle(today.year, today.month),
          subtitle: dayDate(today),
          actions: [
            if (narrow)
              IconButton(
                key: const Key('customiseHome'),
                tooltip: 'Customise Home',
                onPressed: () => showHomeLayoutEditor(context, state),
                icon: Icon(Icons.tune, color: NColors.accent),
              )
            else
              TextButton.icon(
                key: const Key('customiseHome'),
                onPressed: () => showHomeLayoutEditor(context, state),
                icon: const Icon(Icons.tune, size: 18),
                label: const Text('Customise'),
              ),
          ],
        ),
        if (book.review.isNotEmpty) ...[
          Panel(
            color: NColors.warnTint,
            borderColor: NColors.warnBorder,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              children: [
                Icon(Icons.rule, color: NColors.warn, size: 18),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '${book.review.length} ${book.review.length == 1 ? 'entry needs' : 'entries need'} a look before they count.',
                    style: TextStyle(color: NColors.warn),
                  ),
                ),
                TextButton(
                  onPressed: () => state.go(Section.review),
                  child: const Text('Review'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
        if (state.newStatements.isNotEmpty) ...[
          Panel(
            key: const Key('newStatements'),
            color: NColors.accentTint,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              children: [
                Icon(
                  Icons.mark_email_unread_outlined,
                  color: NColors.accent,
                  size: 18,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    state.newStatements.length == 1
                        ? 'A new statement came in from Gmail.'
                        : '${state.newStatements.length} new statements came in from Gmail.',
                  ),
                ),
                TextButton(
                  key: const Key('checkNewStatements'),
                  onPressed: () => showNewStatements(context, state),
                  child: const Text('Check'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
        if (nums.isNotEmpty && !narrow)
          LayoutBuilder(
            builder: (context, c) {
              final cols = c.maxWidth > 900 ? 4 : 2;
              const gap = 12.0;
              final w = (c.maxWidth - gap * (cols - 1)) / cols;
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  for (final n in nums) SizedBox(width: w, child: n.tile()),
                ],
              );
            },
          ),
        // On a phone: the first two as big numbers, the rest as one list
        // that's quick to scan with a thumb.
        if (nums.isNotEmpty && narrow) ...[
          Row(
            children: [
              for (var i = 0; i < nums.length && i < 2; i++) ...[
                if (i > 0) const SizedBox(width: 10),
                Expanded(child: nums[i].tile()),
              ],
            ],
          ),
          if (nums.length > 2) ...[
            const SizedBox(height: 10),
            Panel(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  for (var i = 2; i < nums.length; i++) ...[
                    if (i > 2) Divider(height: 1, color: NColors.rule),
                    nums[i].row(),
                  ],
                ],
              ),
            ),
          ],
        ],
        for (final w in body) ...[const SizedBox(height: 16), w],
      ],
    );
  }
}

/// One number on Home: a box on wide screens, a row on a phone.
class _Num {
  const _Num({
    this.key,
    required this.label,
    required this.value,
    this.footnote,
    this.warn = false,
    this.onTap,
    this.action,
    this.amount,
    this.info,
  });
  final Key? key;
  final String? info;
  final String label;
  final String value;
  final Paise? amount;
  final Widget? footnote;
  final bool warn;
  final VoidCallback? onTap;
  final Widget? action;

  Widget tile() => StatTile(
    key: key,
    label: label,
    value: value,
    amount: amount,
    info: info,
    footnote: footnote,
    warn: warn,
    onTap: onTap,
    action: action,
  );

  TextStyle get _rowStyle => TextStyle(
    fontSize: 16,
    fontWeight: FontWeight.w700,
    color: warn ? NColors.warn : NColors.ink,
    fontFeatures: const [FontFeature.tabularFigures()],
  );

  Widget row() => InkWell(
    key: key,
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(14, 11, 8, 11),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: warn ? NColors.warn : NColors.ink,
                  ),
                ),
                if (footnote != null) ...[
                  const SizedBox(height: 3),
                  DefaultTextStyle.merge(
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: NColors.muted),
                    child: footnote!,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 10),
          if (amount == null)
            Text(value, style: _rowStyle)
          else
            CountUp(amount!, style: _rowStyle),
          if (action != null) ...[const SizedBox(width: 4), action!],
          SizedBox(
            width: 22,
            child: onTap == null
                ? null
                : Icon(Icons.chevron_right, size: 18, color: NColors.muted),
          ),
        ],
      ),
    ),
  );
}

/// Pick what Home shows and drag to order it.
Future<void> showHomeLayoutEditor(BuildContext context, AppState state) =>
    showFormSheet(context, _HomeLayoutEditor(state: state));

class _HomeLayoutEditor extends StatefulWidget {
  const _HomeLayoutEditor({required this.state});
  final AppState state;
  @override
  State<_HomeLayoutEditor> createState() => _HomeLayoutEditorState();
}

class _HomeLayoutEditorState extends State<_HomeLayoutEditor> {
  late final order = [
    ...widget.state.homeLayout,
    for (final (id, _) in homeItems)
      if (!widget.state.homeLayout.contains(id)) id,
  ];
  late final on = {...widget.state.homeLayout};

  @override
  Widget build(BuildContext context) {
    final names = {for (final (id, n) in homeItems) id: n};
    return FormSheet(
      title: 'What Home shows',
      subtitle:
          'Numbers first, then the panels. Drag to reorder. '
          'Saved on this device.',
      fields: [
        SizedBox(
          height: 56.0 * order.length,
          child: ReorderableListView(
            buildDefaultDragHandles: false,
            physics: const NeverScrollableScrollPhysics(),
            onReorderItem: (a, b) =>
                setState(() => order.insert(b, order.removeAt(a))),
            children: [
              for (var i = 0; i < order.length; i++)
                ListTile(
                  key: ValueKey(order[i]),
                  contentPadding: EdgeInsets.zero,
                  leading: ReorderableDragStartListener(
                    index: i,
                    child: const Icon(Icons.drag_indicator),
                  ),
                  title: Text(names[order[i]] ?? order[i]),
                  subtitle: Text(
                    _tileIds.contains(order[i]) ? 'Number' : 'Panel',
                    style: const TextStyle(fontSize: 12),
                  ),
                  trailing: Switch(
                    key: Key('home-${order[i]}'),
                    value: on.contains(order[i]),
                    onChanged: (v) => setState(
                      () => v ? on.add(order[i]) : on.remove(order[i]),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
      actions: [
        TextButton(
          onPressed: () async {
            await widget.state.setPref('home', null);
            if (context.mounted) Navigator.of(context).pop();
          },
          child: const Text('Back to default'),
        ),
        FilledButton(
          key: const Key('saveHome'),
          onPressed: () async {
            await widget.state.setPref('home', [
              for (final id in order)
                if (on.contains(id)) id,
            ]);
            if (context.mounted) Navigator.of(context).pop();
          },
          child: const Text('Save'),
        ),
      ],
    );
  }
}

class _DueSoon extends StatelessWidget {
  const _DueSoon({
    required this.state,
    required this.items,
    required this.today,
  });
  final AppState state;
  final List<DueItem> items;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final book = state.book!;
    return Panel(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionTitle('Due in the next 10 days'),
          if (items.isEmpty) const EmptyNote('Nothing due.'),
          for (final d in items)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 8),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: NColors.rule)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          d.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 14),
                        ),
                        Text(
                          '${dayDate(d.date)} · ${relativeDays(d.date, today)}'
                          '${d.isCard ? '' : ' · ${book.account(d.accountId)?.name ?? ''}'}',
                          style: TextStyle(
                            fontSize: 12,
                            color: d.date.difference(today).inDays <= 4
                                ? NColors.warn
                                : NColors.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    money(d.amount),
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(width: 4),
                  IconButton(
                    tooltip: d.isCard ? 'Log the bill payment' : 'Log it now',
                    icon: const Icon(Icons.check_circle_outline, size: 20),
                    color: NColors.accent,
                    onPressed: () => _log(context, d),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// Pre-fills the confirm card: a card bill becomes a transfer from where
  /// its bills usually come from; a recurring payment uses its template.
  Future<void> _log(BuildContext context, DueItem item) async {
    final Draft draft;
    if (item.isCard) {
      draft = state.quick.parse('${book.account(item.accountId)!.name} bill');
      draft
        ..type = TxnType.transfer
        ..toAccountId = item.accountId
        ..amount = item.amount
        ..date = state.today;
    } else {
      final r = state.book!.recurring.firstWhere(
        (x) => x.id == item.recurringId,
      );
      draft = Draft(text: r.name, date: state.today)
        ..type = r.type
        ..amount = r.amount
        ..accountId = r.accountId
        ..description = r.name
        ..category = r.category
        ..entity = r.entity
        ..partyId = r.partyId
        ..recurringId = r.id;
    }
    await EntryEditor.show(
      context,
      state: state,
      draft: draft,
      title: item.isCard ? 'Pay ${item.title}' : item.title,
      onSave: state.saveDraft,
      attachNew: true,
    );
  }

  NectarBook get book => state.book!;
}

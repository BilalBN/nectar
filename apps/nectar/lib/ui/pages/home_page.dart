import 'package:material_ui/material_ui.dart';
import 'package:nectar_core/nectar_core.dart';

import '../../state/app_state.dart';
import '../entry_editor.dart';
import '../format.dart';
import '../spending.dart';
import '../theme.dart';
import '../txn_row.dart';
import '../widgets.dart';

class HomePage extends StatelessWidget {
  const HomePage({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final book = state.book!;
    final l = state.ledger;
    final today = state.today;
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

    return ListView(
      padding: EdgeInsets.all(isNarrow(context) ? 16 : 24),
      children: [
        PageHeader(
          monthTitle(today.year, today.month),
          subtitle: dayDate(today),
        ),
        if (book.review.isNotEmpty) ...[
          Panel(
            color: NColors.warnTint,
            borderColor: NColors.warnBorder,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              children: [
                const Icon(Icons.rule, color: NColors.warn, size: 18),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '${book.review.length} ${book.review.length == 1 ? 'entry needs' : 'entries need'} a look before they count.',
                    style: const TextStyle(color: NColors.warn),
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
        LayoutBuilder(
          builder: (context, c) {
            final cols = c.maxWidth > 900 ? 4 : 2;
            final tiles = [
              StatTile(
                label: 'Money held · banks, wallets, cash',
                value: money(l.moneyHeld),
                onTap: () => state.go(Section.accounts),
              ),
              StatTile(
                label: 'Card outstanding',
                value: money(l.cardOutstanding),
                onTap: () => state.go(Section.cards),
              ),
              StatTile(
                label: limit == null
                    ? 'Personal spend'
                    : 'Personal spend · limit ${money(limit)}',
                value: money(month.personalSpend),
                footnote: limit == null || limit == 0
                    ? null
                    : LimitBar(fraction: month.personalSpend / limit),
              ),
              StatTile(
                label: 'Others owe me',
                value: moneyShort(l.othersOweMe),
                footnote: Text(
                  'I owe ${moneyShort(l.iOweOthers)}',
                  style: const TextStyle(fontSize: 12, color: NColors.muted),
                ),
                onTap: () => state.go(Section.dues),
              ),
            ];
            tiles.addAll([
              StatTile(
                label: 'Spent this month · all',
                value: money(spentNow),
                footnote: Text(
                  'Last month ${money(spentLast)}',
                  style: const TextStyle(fontSize: 12, color: NColors.muted),
                ),
              ),
              StatTile(
                label: 'Came in this month',
                value: money(month.income),
                footnote: month.invested > 0
                    ? Text(
                        'Invested ${money(month.invested)}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: NColors.muted,
                        ),
                      )
                    : null,
              ),
              StatTile(
                key: const Key('claimsTile'),
                label: 'Claims to come back',
                value: money(toComeBack),
                footnote: Text(
                  claims.isEmpty
                      ? 'Nothing to claim'
                      : claims
                            .take(3)
                            .map(
                              (g) =>
                                  '${g.heading} ${moneyShort(g.outstanding)}',
                            )
                            .join(' · '),
                  style: const TextStyle(fontSize: 12, color: NColors.muted),
                ),
                onTap: () => state.go(Section.claims),
              ),
              StatTile(
                label: 'Due soon · next 10 days',
                value: money(dueTotal),
                warn: due.any((d) => d.date.difference(today).inDays <= 4),
                footnote: Text(
                  '${due.length} ${due.length == 1 ? 'payment' : 'payments'}',
                  style: const TextStyle(fontSize: 12, color: NColors.muted),
                ),
              ),
            ]);
            const gap = 12.0;
            final w = (c.maxWidth - gap * (cols - 1)) / cols;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [for (final t in tiles) SizedBox(width: w, child: t)],
            );
          },
        ),
        if (month.entitySpend.isNotEmpty) ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text(
                'Company spend this month',
                style: TextStyle(fontSize: 12, color: NColors.muted),
              ),
              for (final e in month.entitySpend.entries)
                Chip2(
                  '${e.key} ${money(e.value)}',
                  fg: entityColors(e.key).$1,
                  bg: entityColors(e.key).$2,
                ),
            ],
          ),
        ],
        const SizedBox(height: 20),
        SpendingPanel(state: state),
        const SizedBox(height: 20),
        LayoutBuilder(
          builder: (context, c) {
            final dueCard = _DueSoon(state: state, items: due, today: today);
            final recentCard = Panel(
              padding: const EdgeInsets.fromLTRB(0, 14, 0, 6),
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
            );
            if (c.maxWidth < 860) {
              return Column(
                children: [dueCard, const SizedBox(height: 16), recentCard],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 2, child: dueCard),
                const SizedBox(width: 16),
                Expanded(flex: 3, child: recentCard),
              ],
            );
          },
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
              decoration: const BoxDecoration(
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
        ..partyId = r.partyId;
    }
    await EntryEditor.show(
      context,
      state: state,
      draft: draft,
      title: item.isCard ? 'Pay ${item.title}' : item.title,
      onSave: state.saveDraft,
    );
  }

  NectarBook get book => state.book!;
}

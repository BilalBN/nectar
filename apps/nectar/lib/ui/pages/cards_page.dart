import 'package:material_ui/material_ui.dart';
import 'package:nectar_core/nectar_core.dart';

import '../../state/app_state.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets.dart';

class CardsPage extends StatelessWidget {
  const CardsPage({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final b = state.book!;
    final l = state.ledger;
    final cards = b.accounts.where((a) => a.isCard).toList();
    final due = {
      for (final d in b.dueSoon(state.today, days: 40).where((d) => d.isCard))
        d.accountId!: d,
    };

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        PageHeader(
          'Cards',
          subtitle:
              '${money(l.cardOutstanding)} outstanding · ${cards.length} cards',
          actions: [
            OutlinedButton.icon(
              key: const Key('addStatement'),
              onPressed: () => _addStatement(context, null),
              icon: const Icon(Icons.receipt_long_outlined, size: 18),
              label: const Text('Add statement'),
            ),
          ],
        ),
        if (cards.isEmpty) const EmptyNote('No cards yet.'),
        for (final c in cards) ...[
          _CardPanel(
            state: state,
            card: c,
            due: due[c.id],
            onAddStatement: () => _addStatement(context, c),
          ),
          const SizedBox(height: 12),
        ],
      ],
    );
  }

  Future<void> _addStatement(BuildContext context, Account? card) async {
    final b = state.book!;
    final cards = b.accounts.where((a) => a.isCard).toList();
    if (cards.isEmpty) return;
    var cardId = (card ?? cards.first).id;
    DateTime stmtDate(String id) {
      final a = b.account(id)!;
      final t = state.today;
      final day = a.statementDay ?? t.day;
      var d = DateTime.utc(t.year, t.month, day);
      if (d.isAfter(t)) d = DateTime.utc(t.year, t.month - 1, day);
      return d;
    }

    var date = stmtDate(cardId);
    DateTime? dueDate;
    final total = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (context, setLocal) {
          final v = evaluateArithmetic(total.text);
          final check = v == null
              ? null
              : state.ledger.checkStatement(cardId, date, rupeesToPaise(v));
          return AlertDialog(
            title: const Text('Add a card statement'),
            content: SizedBox(
              width: 420,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: cardId,
                    decoration: const InputDecoration(labelText: 'Card'),
                    items: [
                      for (final c in cards)
                        DropdownMenuItem(value: c.id, child: Text(c.name)),
                    ],
                    onChanged: (v) => setLocal(() {
                      cardId = v ?? cardId;
                      date = stmtDate(cardId);
                    }),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: _DateField(
                          label: 'Statement date',
                          value: date,
                          onPicked: (d) => setLocal(() => date = d),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _DateField(
                          label: 'Due date (optional)',
                          value: dueDate,
                          onPicked: (d) => setLocal(() => dueDate = d),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const Key('statementTotal'),
                    controller: total,
                    autofocus: true,
                    decoration: const InputDecoration(
                      labelText: 'Total due on the statement (₹)',
                    ),
                    onChanged: (_) => setLocal(() {}),
                  ),
                  if (check != null) ...[
                    const SizedBox(height: 14),
                    _CheckLine(check: check),
                  ],
                  const SizedBox(height: 8),
                  const Text(
                    'Reading the PDF itself comes in Phase 3. For now, type the total.',
                    style: TextStyle(fontSize: 12, color: NColors.muted),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: v == null
                    ? null
                    : () => Navigator.pop(context, true),
                child: const Text('Save statement'),
              ),
            ],
          );
        },
      ),
    );
    final v = evaluateArithmetic(total.text);
    if (ok == true && v != null) {
      await state.addStatement(
        CardStatement(
          cardId: cardId,
          date: date,
          total: rupeesToPaise(v),
          dueDate: dueDate,
        ),
      );
    }
  }
}

class _CardPanel extends StatelessWidget {
  const _CardPanel({
    required this.state,
    required this.card,
    required this.due,
    required this.onAddStatement,
  });
  final AppState state;
  final Account card;
  final DueItem? due;
  final VoidCallback onAddStatement;

  @override
  Widget build(BuildContext context) {
    final l = state.ledger;
    final owed = l.cardOwed(card.id);
    final stmt = state.book!.latestStatement(card.id);
    final check = stmt == null
        ? null
        : l.checkStatement(card.id, stmt.date, stmt.total);
    final limit = card.cardLimit;

    return Panel(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 3,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  card.name,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  [
                    if (card.statementDay != null)
                      'Statement on the ${ordinal(card.statementDay!)}',
                    if (card.dueDay != null)
                      'due on the ${ordinal(card.dueDay!)}',
                  ].join(' · '),
                  style: const TextStyle(fontSize: 12, color: NColors.muted),
                ),
                if (limit != null && limit > 0) ...[
                  const SizedBox(height: 10),
                  LimitBar(fraction: owed / limit),
                  const SizedBox(height: 4),
                  Text(
                    '${(100 * owed / limit).toStringAsFixed(0)}% of ${money(limit)} limit used',
                    style: const TextStyle(fontSize: 12, color: NColors.muted),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            flex: 3,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (due != null) ...[
                  Text(
                    // Without this cycle's statement the amount is worked
                    // out from your entries.
                    (stmt != null &&
                            stmt.date.isAfter(
                              state.today.subtract(const Duration(days: 31)),
                            ))
                        ? 'Next bill ${money(due!.amount)}'
                        : 'Next bill about ${money(due!.amount)}',
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    '${dayDate(due!.date)} · ${relativeDays(due!.date, state.today)}',
                    style: TextStyle(
                      fontSize: 12,
                      color: due!.date.difference(state.today).inDays <= 4
                          ? NColors.warn
                          : NColors.muted,
                    ),
                  ),
                ] else
                  const Text(
                    'No bill due soon',
                    style: TextStyle(fontSize: 13, color: NColors.muted),
                  ),
                const SizedBox(height: 10),
                if (check != null) ...[
                  Text(
                    'Statement ${shortDate(stmt!.date)}: ${moneyExact(stmt.total)}',
                    style: const TextStyle(fontSize: 12, color: NColors.muted),
                  ),
                  const SizedBox(height: 4),
                  _CheckLine(check: check),
                ] else
                  TextButton(
                    onPressed: onAddStatement,
                    style: TextButton.styleFrom(padding: EdgeInsets.zero),
                    child: const Text('Add this month’s statement'),
                  ),
              ],
            ),
          ),
          SizedBox(
            width: 140,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                const Text(
                  'Owed now',
                  style: TextStyle(fontSize: 12, color: NColors.muted),
                ),
                Text(
                  moneyExact(owed),
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CheckLine extends StatelessWidget {
  const _CheckLine({required this.check});
  final StatementCheck check;

  @override
  Widget build(BuildContext context) {
    final diff = check.difference;
    return switch (check.status) {
      'Matches' => const Chip2.good('Matches what you logged'),
      'Missing Entries' => Chip2.warn(
        '${moneyExact(diff)} on the statement isn’t logged',
      ),
      _ => Chip2.info(
        'You logged ${moneyExact(-diff)} more — maybe next cycle',
      ),
    };
  }
}

class _DateField extends StatelessWidget {
  const _DateField({
    required this.label,
    required this.value,
    required this.onPicked,
  });
  final String label;
  final DateTime? value;
  final ValueChanged<DateTime> onPicked;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: () async {
      final d = await showDatePicker(
        context: context,
        initialDate: value ?? DateTime.now(),
        firstDate: DateTime(2020),
        lastDate: DateTime(2100),
      );
      if (d != null) onPicked(DateTime.utc(d.year, d.month, d.day));
    },
    child: InputDecorator(
      decoration: InputDecoration(labelText: label),
      child: Text(value == null ? '—' : fullDate(value!)),
    ),
  );
}

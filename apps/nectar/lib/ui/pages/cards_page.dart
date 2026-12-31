import 'package:material_ui/material_ui.dart';
import 'package:nectar_core/nectar_core.dart';

import '../../platform/statement_passwords.dart';
import '../../state/app_state.dart';
import '../format.dart';
import 'statement_page.dart';
import '../theme.dart';
import '../widgets.dart';

class CardsPage extends StatelessWidget {
  const CardsPage({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final b = state.book!;
    final l = state.ledger;
    final cards = b.accounts.where((a) => a.isCard && !a.archived).toList();
    final due = {
      for (final d in b.dueSoon(state.today, days: 40).where((d) => d.isCard))
        d.accountId!: d,
    };

    return ListView(
      padding: EdgeInsets.all(isNarrow(context) ? 16 : 24),
      children: [
        PageHeader(
          'Cards',
          subtitle:
              '${money(l.cardOutstanding)} outstanding · ${cards.length} cards',
          actions: [
            // A card statement PDF: the card is found from its number.
            FilledButton.icon(
              key: const Key('statementPdf'),
              onPressed: () => checkStatement(context, state, null),
              icon: const Icon(Icons.upload_file_outlined, size: 18),
              label: const Text('Add statement PDF'),
            ),
            OutlinedButton.icon(
              key: const Key('addStatement'),
              onPressed: () => _addStatement(context, null),
              icon: const Icon(Icons.edit_note_outlined, size: 18),
              label: const Text('Type a total'),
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
    final cards = b.accounts.where((a) => a.isCard && !a.archived).toList();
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
                  Text(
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

    final left = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          card.name,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        Text(
          [
            if (card.statementDay != null)
              'Statement on the ${ordinal(card.statementDay!)}',
            if (card.dueDay != null) 'due on the ${ordinal(card.dueDay!)}',
          ].join(' · '),
          style: TextStyle(fontSize: 12, color: NColors.muted),
        ),
        if (limit != null && limit > 0) ...[
          const SizedBox(height: 10),
          LimitBar(fraction: owed / limit),
          const SizedBox(height: 4),
          Text(
            '${(100 * owed / limit).toStringAsFixed(0)}% of ${money(limit)} limit used',
            style: TextStyle(fontSize: 12, color: NColors.muted),
          ),
        ],
      ],
    );
    final middle = Column(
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
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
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
          Text(
            'No bill due soon',
            style: TextStyle(fontSize: 13, color: NColors.muted),
          ),
        const SizedBox(height: 10),
        if (check != null) ...[
          Text(
            'Statement ${shortDate(stmt!.date)}: ${moneyExact(stmt.total)}',
            style: TextStyle(fontSize: 12, color: NColors.muted),
          ),
          const SizedBox(height: 4),
          _CheckLine(check: check),
        ] else
          TextButton(
            onPressed: onAddStatement,
            style: TextButton.styleFrom(padding: EdgeInsets.zero),
            child: const Text('Type this month’s statement total'),
          ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            OutlinedButton.icon(
              key: Key('statementPdf-${card.id}'),
              onPressed: () => checkStatement(context, state, card),
              icon: const Icon(Icons.upload_file_outlined, size: 16),
              label: const Text('Statement PDF'),
            ),
            _PasswordButton(card: card),
          ],
        ),
      ],
    );
    final right = Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text('Owed now', style: TextStyle(fontSize: 12, color: NColors.muted)),
        Text(
          owed < 0 ? '${moneyExact(-owed)} in credit' : moneyExact(owed),
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: owedColor(owed),
          ),
        ),
      ],
    );
    if (isNarrow(context)) {
      return Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: left),
                right,
              ],
            ),
            const SizedBox(height: 12),
            middle,
          ],
        ),
      );
    }
    return Panel(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(flex: 3, child: left),
          const SizedBox(width: 16),
          Expanded(flex: 3, child: middle),
          SizedBox(width: 140, child: right),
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
      _ => Chip2.info('You logged ${moneyExact(-diff)} more, maybe next cycle'),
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
      child: Text(value == null ? '-' : fullDate(value!)),
    ),
  );
}

/// This card's statement password: saved once, used for every month's PDF.
/// Kept on this device only; never shown again once saved.
class _PasswordButton extends StatefulWidget {
  const _PasswordButton({required this.card});
  final Account card;

  @override
  State<_PasswordButton> createState() => _PasswordButtonState();
}

class _PasswordButtonState extends State<_PasswordButton> {
  bool? saved;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final all = await StatementPasswords.instance.all();
    if (mounted) setState(() => saved = all.containsKey(widget.card.id));
  }

  Future<void> _edit() async {
    final c = TextEditingController();
    final r = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const Key('cardPassword'),
        title: Text('${widget.card.name} statement password'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              saved == true
                  ? 'A password is saved. Type a new one to change it.'
                  : 'The password the bank uses for this card\'s statement '
                        'PDFs. It\'s the same every month.',
              style: TextStyle(fontSize: 13, color: NColors.muted),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const Key('cardPasswordField'),
              controller: c,
              autofocus: true,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Password'),
              onSubmitted: (v) => Navigator.of(ctx).pop(v),
            ),
            const SizedBox(height: 6),
            Text(
              'Kept only on this device, never synced or backed up.',
              style: TextStyle(fontSize: 12, color: NColors.muted),
            ),
          ],
        ),
        actions: [
          if (saved == true)
            TextButton(
              key: const Key('forgetCardPassword'),
              onPressed: () => Navigator.of(ctx).pop('\u0000forget'),
              child: const Text('Forget it'),
            ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('saveCardPassword'),
            onPressed: () => Navigator.of(ctx).pop(c.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    // (The box isn't disposed here: the dialog is still closing.)
    if (r == null) return;
    if (r == '\u0000forget') {
      await StatementPasswords.instance.remove(widget.card.id);
    } else if (r.isNotEmpty) {
      await StatementPasswords.instance.save(widget.card.id, r);
    }
    await _load();
  }

  @override
  Widget build(BuildContext context) => TextButton.icon(
    key: Key('statementPassword-${widget.card.id}'),
    onPressed: saved == null ? null : _edit,
    icon: Icon(saved == true ? Icons.key : Icons.key_off_outlined, size: 16),
    label: Text(saved == true ? 'Password saved' : 'Set statement password'),
  );
}

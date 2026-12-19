// Regular payments: EMIs, SIPs, subscriptions, family support. Which are
// paid this month, which are due, and editing them. Entries are matched to
// them by amount, category, account and day; no special words needed.
import 'package:material_ui/material_ui.dart';
import 'package:nectar_core/nectar_core.dart';

import '../../state/app_state.dart';
import '../business/common.dart' show MoneyText, TileGrid, muted, readMoney;
import '../form_sheet.dart';
import '../format.dart';
import '../info.dart';
import '../theme.dart';
import '../widgets.dart';

String _ordinal(int d) {
  if (d >= 11 && d <= 13) return '${d}th';
  return switch (d % 10) {
    1 => '${d}st',
    2 => '${d}nd',
    3 => '${d}rd',
    _ => '${d}th',
  };
}

class RegularPage extends StatelessWidget {
  const RegularPage({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final b = state.book!;
    final today = state.today;
    final narrow = isNarrow(context);
    final rows = [
      for (final r in b.recurring) (r: r, st: recurringStatus(b, r, today)),
    ]..sort((a, c) => a.r.dayOfMonth.compareTo(c.r.dayOfMonth));
    int count(RecurringState s) => rows.where((x) => x.st.state == s).length;
    final monthly = rows
        .where((x) => !x.r.paused)
        .fold<Paise>(0, (t, x) => t + x.r.amount);
    final left = rows
        .where(
          (x) =>
              x.st.state == RecurringState.due ||
              x.st.state == RecurringState.overdue,
        )
        .fold<Paise>(0, (t, x) => t + x.r.amount);

    Widget status(({RecurringState state, DateTime date, Txn? paidBy}) st) =>
        switch (st.state) {
          RecurringState.paid => Chip2.good(
            'Paid ${shortDate(st.paidBy!.date)}',
          ),
          RecurringState.due => Chip2.info('Due ${shortDate(st.date)}'),
          RecurringState.overdue => Chip2.warn(
            'Overdue since ${shortDate(st.date)}',
          ),
          RecurringState.paused => const Chip2.quiet('Paused'),
        };

    return ListView(
      padding: EdgeInsets.all(narrow ? 16 : 24),
      children: [
        PageHeader(
          'Regular payments',
          info:
              'EMIs, SIPs, subscriptions and other payments that repeat '
              'every month. An entry counts as one when it looks like it: '
              'about the same amount, and the same category or account, '
              'near its day. You don\'t need to type special words. Open an '
              'entry to change what it counts as.',
          actions: [
            FilledButton.icon(
              key: const Key('addRegular'),
              onPressed: () => showRegularEditor(context, state),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Add'),
            ),
          ],
        ),
        TileGrid(
          tiles: [
            StatTile(
              label: 'Each month',
              value: money(monthly),
              amount: monthly,
              footnote: Text('${rows.length} payments'),
            ),
            StatTile(
              key: const Key('regularPaid'),
              label: 'Paid this month',
              value: '${count(RecurringState.paid)}',
              footnote: Text(
                'of ${rows.length - count(RecurringState.paused)}',
              ),
            ),
            StatTile(
              key: const Key('regularLeft'),
              label: 'Still to pay',
              value: money(left),
              amount: left,
              warn: count(RecurringState.overdue) > 0,
              footnote: Text(
                count(RecurringState.overdue) > 0
                    ? '${count(RecurringState.overdue)} overdue'
                    : '${count(RecurringState.due)} coming up',
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Panel(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: rows.isEmpty
              ? const Padding(
                  padding: EdgeInsets.all(16),
                  child: EmptyNote('No regular payments yet.'),
                )
              : Column(
                  children: [
                    for (final (i, x) in rows.indexed) ...[
                      if (i > 0) const Divider(height: 1),
                      InkWell(
                        key: Key('regular-${x.r.id}'),
                        onTap: () => showRegularEditor(context, state, x.r),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 10,
                          ),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 44,
                                child: Text(
                                  _ordinal(x.r.dayOfMonth),
                                  style: TextStyle(
                                    color: NColors.muted,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      x.r.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontWeight: FontWeight.w500,
                                        color: x.r.paused
                                            ? NColors.muted
                                            : NColors.ink,
                                      ),
                                    ),
                                    muted(
                                      [
                                        b.account(x.r.accountId)?.name ?? '',
                                        ?x.r.category,
                                      ].where((s) => s.isNotEmpty).join(' · '),
                                      size: 12,
                                    ),
                                    if (narrow) ...[
                                      const SizedBox(height: 4),
                                      status(x.st),
                                    ],
                                  ],
                                ),
                              ),
                              if (!narrow) ...[
                                status(x.st),
                                const SizedBox(width: 16),
                              ],
                              MoneyText(x.r.amount),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
        ),
        const SizedBox(height: 8),
        muted(
          'Monthly limits for each category are on the Categories page; the '
          'overall monthly limit is in Settings.',
          size: 12,
        ),
      ],
    );
  }
}

Future<void> showRegularEditor(
  BuildContext context,
  AppState s, [
  Recurring? r,
]) => showFormSheet(context, _Editor(state: s, r: r));

class _Editor extends StatefulWidget {
  const _Editor({required this.state, this.r});
  final AppState state;
  final Recurring? r;
  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  Recurring? get r => widget.r;
  late final name = TextEditingController(text: r?.name ?? '');
  late final amount = TextEditingController(
    text: r == null ? '' : amountInput(r!.amount),
  );
  late final words = TextEditingController(
    text: r?.matchWords.join(', ') ?? '',
  );
  late int day = r?.dayOfMonth ?? 1;
  late String? accountId =
      r?.accountId ??
      widget.state.book!.accounts.where((a) => !a.archived).firstOrNull?.id;
  late TxnType type = r?.type ?? TxnType.expense;
  late String? category = r?.category;
  late String? entity = r?.entity ?? 'Personal';
  late bool paused = r?.paused ?? false;
  String? error;

  Future<void> save() async {
    final a = readMoney(amount.text);
    if (name.text.trim().isEmpty) {
      return setState(() => error = 'Give it a name.');
    }
    if (a == null || a <= 0 || accountId == null) {
      return setState(() => error = 'Enter the amount and the account.');
    }
    await widget.state.saveRecurring(
      Recurring(
        id: r?.id ?? newId(),
        name: name.text.trim(),
        matchWords: [
          for (final w in words.text.split(','))
            if (w.trim().isNotEmpty) w.trim(),
        ],
        amount: a,
        dayOfMonth: day,
        accountId: accountId!,
        type: type,
        category: category,
        entity: entity,
        paused: paused,
      ),
    );
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.state.book!;
    final paid = r == null
        ? null
        : recurringStatus(b, r!, widget.state.today).paidBy;
    return FormSheet(
      onSubmit: save,
      title: r == null ? 'New regular payment' : r!.name,
      fields: [
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(error!, style: TextStyle(color: NColors.danger)),
          ),
        LabeledField(
          fieldKey: const Key('regularName'),
          label: 'Name',
          controller: name,
          hint: 'SIP 4th set, EMI i20, Gemini…',
        ),
        Row(
          children: [
            Expanded(
              child: LabeledField(
                fieldKey: const Key('regularAmount'),
                label: 'Amount (Rs)',
                controller: amount,
                number: true,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: LabeledPicker<int>(
                label: 'Day of the month',
                value: day,
                items: {for (var d = 1; d <= 31; d++) d: _ordinal(d)},
                onChanged: (v) => setState(() => day = v),
              ),
            ),
          ],
        ),
        LabeledPicker<String?>(
          label: 'From account',
          value: accountId,
          items: {
            for (final a in b.accounts)
              if (!a.archived || a.id == accountId) a.id: a.name,
          },
          onChanged: (v) => setState(() => accountId = v),
        ),
        Row(
          children: [
            Expanded(
              child: LabeledPicker<TxnType>(
                label: 'Kind',
                value: type,
                items: {
                  for (final t in const [
                    TxnType.expense,
                    TxnType.transfer,
                    TxnType.lent,
                    TxnType.repaid,
                  ])
                    t: t.label,
                },
                onChanged: (v) => setState(() => type = v),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: LabeledPicker<String?>(
                label: 'Category',
                value: category,
                items: {
                  null: '-',
                  for (final c in b.categories) c.name: c.name,
                  if (category != null &&
                      b.categories.every((c) => c.name != category))
                    category: category!,
                },
                onChanged: (v) => setState(() => category = v),
              ),
            ),
          ],
        ),
        LabeledPicker<String?>(
          label: 'Company',
          value: entity,
          items: {
            for (final e in b.entities) e: e,
            if (entity != null && !b.entities.contains(entity)) entity: entity!,
          },
          onChanged: (v) => setState(() => entity = v),
        ),
        LabeledField(
          label: 'Words that point to it (optional)',
          controller: words,
          hint: 'i20, Gemini',
          help:
              'Not needed: amount, category, account and day are usually '
              'enough. Separate with commas.',
        ),
        SwitchListTile(
          key: const Key('regularPaused'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Paused'),
          subtitle: const Text('Not expected for now: never shown as due'),
          value: paused,
          onChanged: (v) => setState(() => paused = v),
        ),
        if (paid != null)
          Row(
            children: [
              Icon(Icons.check_circle, size: 16, color: NColors.accent),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Paid this month: ${paid.description.isEmpty ? paid.type.label : paid.description}, '
                  '${shortDate(paid.date)}, ${moneyExact(paid.amount)}',
                  style: const TextStyle(fontSize: 13),
                ),
              ),
              TextButton(
                key: const Key('notThisOne'),
                onPressed: () async {
                  await widget.state.linkRecurring(paid.id, '');
                  if (context.mounted) Navigator.of(context).pop();
                },
                child: const Text('Not this one'),
              ),
            ],
          ),
      ],
      actions: [
        if (r != null)
          TextButton(
            key: const Key('deleteRegular'),
            onPressed: () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (c) => AlertDialog(
                  title: Text('Delete ${r!.name}?'),
                  content: const Text(
                    'Past entries stay; it just stops being expected.',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(c, false),
                      child: const Text('Cancel'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(c, true),
                      child: const Text('Delete'),
                    ),
                  ],
                ),
              );
              if (ok == true) {
                await widget.state.deleteRecurring(r!.id);
                if (context.mounted) Navigator.of(context).pop();
              }
            },
            child: Text('Delete', style: TextStyle(color: NColors.danger)),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('saveRegular'),
          onPressed: save,
          child: const Text('Save'),
        ),
      ],
    );
  }
}

/// On an entry: which regular payment it counts as, with a way to change it.
class RecurringLink extends StatelessWidget {
  const RecurringLink({super.key, required this.state, required this.txn});
  final AppState state;
  final Txn txn;

  @override
  Widget build(BuildContext context) {
    final b = state.book!;
    if (b.recurring.isEmpty) return const SizedBox.shrink();
    final r = recurringFor(b, txn);
    final said = b.recurringLinks[txn.id];
    if (r == null && said == null && txn.type != TxnType.expense) {
      return const SizedBox.shrink();
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          Icons.event_repeat,
          size: 16,
          color: r == null ? NColors.muted : NColors.accent,
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            r == null ? 'Not a regular payment' : 'Counts as ${r.name}',
            style: TextStyle(
              fontSize: 13,
              color: r == null ? NColors.muted : NColors.ink,
            ),
          ),
        ),
        PopupMenuButton<String>(
          key: const Key('changeRegular'),
          tooltip: 'Change what this counts as',
          icon: Icon(Icons.edit_outlined, size: 16, color: NColors.muted),
          onSelected: (v) =>
              state.linkRecurring(txn.id, v == '*auto' ? null : v),
          itemBuilder: (_) => [
            for (final x in b.recurring)
              CheckedPopupMenuItem(
                value: x.id,
                checked: r?.id == x.id,
                child: Text('${x.name} · ${moneyShort(x.amount)}'),
              ),
            const PopupMenuDivider(),
            CheckedPopupMenuItem(
              value: '',
              checked: said == '',
              child: const Text('Not a regular payment'),
            ),
            const PopupMenuItem(
              value: '*auto',
              child: Text('Let Nectar decide'),
            ),
          ],
        ),
      ],
    );
  }
}

/// Whether an entry counts in monthly spend (Total out, the pie, the
/// limit). Loan payoffs are left out on their own; you can switch any
/// spending entry in or out.
class SpendSwitch extends StatelessWidget {
  const SpendSwitch({super.key, required this.state, required this.txn});
  final AppState state;
  final Txn txn;

  static bool shows(Txn t) => isSpending(t) || isInvesting(t);

  @override
  Widget build(BuildContext context) {
    if (!shows(txn)) return const SizedBox.shrink();
    final b = state.book!;
    final on = inSpend(b, txn);
    return spendSwitchRow(
      on: on,
      why: !on && b.spendOverrides[txn.id] == null && isLoanPayment(txn)
          ? 'Paying off a loan: not this month\'s spending'
          : null,
      onChanged: (v) => state.setInSpend(txn.id, v),
    );
  }
}

Widget spendSwitchRow({
  required bool on,
  String? why,
  required ValueChanged<bool> onChanged,
}) => Row(
  mainAxisSize: MainAxisSize.min,
  children: [
    Icon(
      Icons.donut_large_outlined,
      size: 16,
      color: on ? NColors.accent : NColors.muted,
    ),
    const SizedBox(width: 6),
    Flexible(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            on ? 'Counts in monthly spend' : 'Left out of monthly spend',
            style: TextStyle(
              fontSize: 13,
              color: on ? NColors.ink : NColors.muted,
            ),
          ),
          if (why != null)
            Text(why, style: TextStyle(fontSize: 11, color: NColors.muted)),
        ],
      ),
    ),
    const SizedBox(width: 6),
    SizedBox(
      height: 28,
      child: FittedBox(
        child: Switch(
          key: const Key('countInSpend'),
          value: on,
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          onChanged: onChanged,
        ),
      ),
    ),
  ],
);

/// What a new entry will count as, for the confirm card.
Widget recurringHint(Recurring r) {
  return Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Row(
      children: [
        Icon(Icons.event_repeat, size: 16, color: NColors.accent),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            'Counts as ${r.name}',
            key: const Key('countsAs'),
            style: const TextStyle(fontSize: 13),
          ),
        ),
        const SizedBox(width: 4),
        const InfoDot(
          'Matched by amount, category, account and day. After saving, open '
          'the entry to change it.',
          size: 13,
        ),
      ],
    ),
  );
}

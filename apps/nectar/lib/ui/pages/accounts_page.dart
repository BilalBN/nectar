import 'package:material_ui/material_ui.dart';
import 'package:nectar_core/nectar_core.dart';

import '../../state/app_state.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets.dart';

class AccountsPage extends StatelessWidget {
  const AccountsPage({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final b = state.book!;
    final l = state.ledger;
    final money0 = b.accounts.where((a) => !a.isCard).toList();
    final cards = b.accounts.where((a) => a.isCard).toList();

    return ListView(
      padding: EdgeInsets.all(isNarrow(context) ? 16 : 24),
      children: [
        PageHeader(
          'Accounts',
          subtitle:
              'Held ${money(l.moneyHeld)} · cards owe ${money(l.cardOutstanding)}',
        ),
        _group(context, 'Banks, wallets and cash', money0),
        const SizedBox(height: 16),
        _group(context, 'Credit cards', cards),
        const SizedBox(height: 12),
        const Text(
          'Tip: type the balance your bank app shows to check Nectar against it.',
          style: TextStyle(fontSize: 12, color: NColors.muted),
        ),
      ],
    );
  }

  Widget _group(BuildContext context, String title, List<Account> list) {
    final l = state.ledger;
    final narrow = isNarrow(context);
    return Panel(
      padding: const EdgeInsets.fromLTRB(0, 14, 0, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SectionTitle(title),
          ),
          for (final a in list)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: NColors.rule)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                a.name,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                            if (a.ownership == Ownership.thirdParty) ...[
                              const SizedBox(width: 8),
                              const Chip2.info('Someone else’s'),
                            ],
                            if (a.ownership == Ownership.company) ...[
                              const SizedBox(width: 8),
                              const Chip2.quiet('Company'),
                            ],
                          ],
                        ),
                        Text(
                          [
                            a.kind.label,
                            if (a.aliases.isNotEmpty)
                              'also “${a.aliases.join('”, “')}”',
                          ].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            color: NColors.muted,
                          ),
                        ),
                        if (narrow && state.book!.actuals[a.id] != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: _actual(a),
                          ),
                      ],
                    ),
                  ),
                  if (!narrow) _actual(a),
                  SizedBox(
                    width: narrow ? 112 : 130,
                    child: Text(
                      a.isCard
                          ? '${money(l.cardOwed(a.id))} owed'
                          : moneyExact(l.balance(a.id)),
                      textAlign: TextAlign.right,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  PopupMenuButton<String>(
                    tooltip: 'More',
                    icon: const Icon(Icons.more_horiz, size: 20),
                    onSelected: (v) => v == 'actual'
                        ? _setActual(context, a)
                        : _editNames(context, a),
                    itemBuilder: (_) => const [
                      PopupMenuItem(
                        value: 'actual',
                        child: Text('Enter bank’s balance'),
                      ),
                      PopupMenuItem(
                        value: 'names',
                        child: Text('Names and ownership'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// "Bank says ₹31,507 · matches" or "· off by ₹240".
  Widget _actual(Account a) {
    final act = state.book!.actuals[a.id];
    if (act == null) return const SizedBox.shrink();
    final ours = a.isCard
        ? state.ledger.cardOwed(a.id)
        : state.ledger.balance(a.id);
    final diff = act.amount - ours;
    return Padding(
      padding: const EdgeInsets.only(right: 12),
      child: diff.abs() < 100
          ? Chip2.good('Bank agrees · ${shortDate(act.asOf)}')
          : Chip2.warn(
              'Bank ${moneyExact(act.amount)} · off by ${moneyExact(diff.abs())}',
            ),
    );
  }

  Future<void> _setActual(BuildContext context, Account a) async {
    final c = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(
          a.isCard
              ? 'What the card app says you owe'
              : 'Balance in the bank app',
        ),
        content: SizedBox(
          width: 360,
          child: TextField(
            controller: c,
            autofocus: true,
            decoration: InputDecoration(labelText: '${a.name} (₹)'),
            onSubmitted: (_) => Navigator.pop(context, true),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Compare'),
          ),
        ],
      ),
    );
    final v = evaluateArithmetic(c.text);
    if (ok == true && v != null) {
      await state.setActualBalance(a.id, rupeesToPaise(v));
    }
  }

  Future<void> _editNames(BuildContext context, Account a) async {
    final name = TextEditingController(text: a.name);
    final aliases = TextEditingController(text: a.aliases.join(', '));
    var ownership = a.ownership;
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (context, setLocal) => AlertDialog(
          title: const Text('Names and ownership'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: name,
                  decoration: const InputDecoration(labelText: 'Name'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: aliases,
                  decoration: const InputDecoration(
                    labelText: 'Other names, comma separated',
                    helperText:
                        'e.g. the business sheet’s “Bilal - HDFC Savings”',
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<Ownership>(
                  initialValue: ownership,
                  decoration: const InputDecoration(labelText: 'Whose money'),
                  items: const [
                    DropdownMenuItem(value: Ownership.own, child: Text('Mine')),
                    DropdownMenuItem(
                      value: Ownership.company,
                      child: Text('A company’s'),
                    ),
                    DropdownMenuItem(
                      value: Ownership.thirdParty,
                      child: Text('Someone else’s, I use it'),
                    ),
                  ],
                  onChanged: (v) => setLocal(() => ownership = v ?? ownership),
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
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (ok != true || name.text.trim().isEmpty) return;
    await state.saveAccount(
      a.copyWith(
        name: name.text.trim(),
        aliases: [
          for (final s in aliases.text.split(','))
            if (s.trim().isNotEmpty) s.trim(),
        ],
        ownership: ownership,
      ),
    );
  }
}

import 'package:material_ui/material_ui.dart';
import 'package:nectar_core/nectar_core.dart';

import '../../state/app_state.dart';
import '../format.dart';
import '../theme.dart';
import '../editors.dart';
import '../widgets.dart';
import 'statement_page.dart';

class AccountsPage extends StatefulWidget {
  const AccountsPage({super.key, required this.state});
  final AppState state;

  @override
  State<AccountsPage> createState() => _AccountsPageState();
}

class _AccountsPageState extends State<AccountsPage> {
  AppState get state => widget.state;
  final search = TextEditingController();

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  /// Name, nickname, kind, bank code or last four digits.
  bool _matches(Account a) {
    final q = search.text.trim().toLowerCase();
    if (q.isEmpty) return true;
    final hay = [
      a.name,
      a.kind.label,
      ...a.aliases,
      ?a.last4,
      if (a.archived) 'archived',
    ].join(' ').toLowerCase();
    return q.split(RegExp(r'\s+')).every(hay.contains);
  }

  @override
  Widget build(BuildContext context) {
    final b = state.book!;
    final l = state.ledger;
    final shown = b.accounts.where(_matches).toList();
    final money0 = shown.where((a) => !a.isCard && !a.archived).toList();
    final cards = shown.where((a) => a.isCard && !a.archived).toList();
    final archived = shown.where((a) => a.archived).toList();

    return ListView(
      padding: EdgeInsets.all(isNarrow(context) ? 16 : 24),
      children: [
        PageHeader(
          'Accounts',
          subtitle:
              'Held ${money(l.moneyHeld)} · cards owe ${money(l.cardOutstanding)}',
          actions: [
            FilledButton.icon(
              key: const Key('addAccount'),
              onPressed: () => showAccountEditor(context, state),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Add account or card'),
            ),
          ],
        ),
        TextField(
          key: const Key('accountSearch'),
          controller: search,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            hintText: 'Search accounts and cards: name, bank, last 4 digits',
            prefixIcon: const Icon(Icons.search, size: 20),
            suffixIcon: search.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear',
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: () => setState(search.clear),
                  ),
            isDense: true,
            filled: true,
            fillColor: NColors.surface,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: NColors.border),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: NColors.border),
            ),
          ),
        ),
        const SizedBox(height: 16),
        if (shown.isEmpty)
          EmptyNote('Nothing matches "${search.text.trim()}".'),
        if (money0.isNotEmpty || search.text.isEmpty)
          _group(context, 'Banks, wallets and cash', money0),
        if (cards.isNotEmpty || search.text.isEmpty) ...[
          const SizedBox(height: 16),
          _group(context, 'Credit cards', cards),
        ],
        if (archived.isNotEmpty) ...[
          const SizedBox(height: 16),
          _group(context, 'Archived', archived),
        ],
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
            InkWell(
              key: Key('account-${a.id}'),
              onTap: () => showAccountEditor(context, state, account: a),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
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
                            ? owedText(l.cardOwed(a.id))
                            : moneyExact(l.balance(a.id)),
                        textAlign: TextAlign.right,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: a.isCard
                              ? owedColor(l.cardOwed(a.id))
                              : balanceColor(l.balance(a.id)),
                        ),
                      ),
                    ),
                    PopupMenuButton<String>(
                      tooltip: 'More',
                      icon: const Icon(Icons.more_horiz, size: 20),
                      onSelected: (v) => switch (v) {
                        'actual' => _setActual(context, a),
                        'statement' => checkStatement(context, state, a),
                        _ => showAccountEditor(context, state, account: a),
                      },
                      itemBuilder: (_) => [
                        const PopupMenuItem(
                          value: 'edit',
                          child: Text('Edit details'),
                        ),
                        const PopupMenuItem(
                          value: 'actual',
                          child: Text('Enter bank\'s balance'),
                        ),
                        // Reading statements needs the Mac's processing.
                        if (!narrow)
                          const PopupMenuItem(
                            value: 'statement',
                            child: Text('Check with a statement…'),
                          ),
                      ],
                    ),
                  ],
                ),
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
}

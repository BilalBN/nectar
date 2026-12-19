// Dues: tap a person to see every entry with them, oldest to newest
// adding up to what you owe each other now.

import 'package:material_ui/material_ui.dart';
import 'package:nectar_core/nectar_core.dart';

import '../state/app_state.dart';
import 'editors.dart';
import 'form_sheet.dart';
import 'format.dart';
import 'pages/ledger_page.dart';
import 'theme.dart';
import 'widgets.dart';

Future<void> showPartyHistory(
  BuildContext context,
  AppState state,
  Party party,
) => showFormSheet<void>(
  context,
  PartyHistory(state: state, partyId: party.id),
  maxWidth: 680,
);

/// "Owes me ₹500", "I owe ₹500", or "Settled".
String dueWords(Paise net) => net.abs() < 100
    ? 'Settled'
    : net > 0
    ? 'Owes me ${moneyExact(net)}'
    : 'I owe ${moneyExact(-net)}';

/// What an entry was, from the dues point of view.
String dueKind(Txn t, Paise change) => switch (t.type) {
  TxnType.lent => 'Lent',
  TxnType.gotBack => 'Got back',
  TxnType.borrowed => 'Borrowed',
  TxnType.repaid => 'Repaid',
  TxnType.expense => 'To claim',
  TxnType.transfer => change < 0 ? 'Borrowed' : 'Repaid',
  _ => t.type.label,
};

class PartyHistory extends StatelessWidget {
  const PartyHistory({super.key, required this.state, required this.partyId});
  final AppState state;
  final String partyId;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        final b = state.book!;
        final p = b.party(partyId);
        if (p == null) return const SizedBox.shrink();
        final l = state.ledger;
        final due = l.due(p.id);
        final lines = l.dueLines(p.id).reversed.toList();
        final opening = p.openingTheyOwe - p.openingIOwe;
        final narrow = isNarrow(context);
        return FormSheet(
          title: p.name,
          subtitle:
              '${dueWords(due.net)} · ${lines.length} '
              '${lines.length == 1 ? 'entry' : 'entries'}',
          fields: [
            Text(
              '+ adds to what they owe me, - adds to what I owe them. '
              'Tap an entry to open it.',
              style: TextStyle(fontSize: 12, color: NColors.muted),
            ),
            const SizedBox(height: 6),
            if (lines.isEmpty && opening == 0)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  'No entries with ${p.name} yet.',
                  style: TextStyle(color: NColors.muted),
                ),
              ),
            for (final x in lines)
              _Line(
                key: Key('dueLine-${x.txn.id}'),
                date: fullDate(x.txn.date),
                what: x.txn.description.isEmpty
                    ? x.txn.type.label
                    : x.txn.description,
                detail: [
                  dueKind(x.txn, x.change),
                  b.account(x.txn.accountId)?.name ?? '',
                ].where((s) => s.isNotEmpty).join(' · '),
                change: x.change,
                after: x.balance,
                narrow: narrow,
                onTap: () => editEntry(context, state, x.txn),
              ),
            if (opening != 0)
              _Line(
                key: const Key('dueOpening'),
                date: '',
                what: 'Opening amount',
                detail: 'Before these entries. Change it with Edit.',
                change: opening,
                after: opening,
                narrow: narrow,
              ),
          ],
          actions: [
            TextButton.icon(
              key: const Key('editParty'),
              onPressed: () => showPartyEditor(context, state, party: p),
              icon: const Icon(Icons.edit_outlined, size: 16),
              label: const Text('Edit'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Done'),
            ),
          ],
        );
      },
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({
    super.key,
    required this.date,
    required this.what,
    required this.detail,
    required this.change,
    required this.after,
    required this.narrow,
    this.onTap,
  });
  final String date, what, detail;
  final Paise change, after;
  final bool narrow;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final sub = [if (narrow && date.isNotEmpty) date, detail].join(' · ');
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 9),
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: NColors.rule)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!narrow)
              SizedBox(
                width: 92,
                child: Text(
                  date,
                  style: TextStyle(fontSize: 13, color: NColors.muted),
                ),
              ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    what,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 14),
                  ),
                  Text(
                    sub,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: NColors.muted),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  '${change > 0 ? '+' : '-'}${moneyExact(change.abs())}',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: change > 0 ? NColors.accent : NColors.ink,
                  ),
                ),
                Text(
                  dueWords(after),
                  style: TextStyle(fontSize: 12, color: NColors.muted),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

import 'package:material_ui/material_ui.dart';

import '../../state/app_state.dart';
import '../editors.dart';
import '../format.dart';
import '../party_history.dart';
import '../theme.dart';
import '../widgets.dart';

class DuesPage extends StatefulWidget {
  const DuesPage({super.key, required this.state});
  final AppState state;

  @override
  State<DuesPage> createState() => _DuesPageState();
}

class _DuesPageState extends State<DuesPage> {
  bool showSettled = false;

  @override
  Widget build(BuildContext context) {
    final b = widget.state.book!;
    final l = widget.state.ledger;
    final dues = [
      for (final p in b.parties)
        if (showSettled || !p.archived) l.due(p.id),
    ]..sort((a, c) => c.net.abs().compareTo(a.net.abs()));
    final shown = dues.where((d) => showSettled || d.net.abs() >= 100).toList();

    return ListView(
      padding: EdgeInsets.all(isNarrow(context) ? 16 : 24),
      children: [
        PageHeader(
          'Dues',
          subtitle:
              'Others owe me ${money(l.othersOweMe)} · I owe ${money(l.iOweOthers)}',
          actions: [
            FilterChip(
              label: const Text('Show settled and archived'),
              selected: showSettled,
              onSelected: (v) => setState(() => showSettled = v),
            ),
            FilledButton.icon(
              key: const Key('addParty'),
              onPressed: () => showPartyEditor(context, widget.state),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Add person or company'),
            ),
          ],
        ),
        Panel(
          padding: const EdgeInsets.fromLTRB(0, 6, 0, 6),
          child: Column(
            children: [
              if (shown.isEmpty) const EmptyNote('Everyone is settled.'),
              for (final d in shown)
                InkWell(
                  key: Key('party-${d.party.id}'),
                  onTap: () => showPartyHistory(context, widget.state, d.party),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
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
                                d.party.archived
                                    ? '${d.party.name} (archived)'
                                    : d.party.name,
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              Text(
                                [
                                  d.party.kind.label,
                                  if (d.lent > 0) 'lent ${money(d.lent)}',
                                  if (d.reimbursable > 0)
                                    'to claim ${money(d.reimbursable)}',
                                  if (d.gotBack > 0)
                                    'got back ${money(d.gotBack)}',
                                  if (d.borrowed > 0)
                                    'borrowed ${money(d.borrowed)}',
                                  if (d.repaid > 0) 'repaid ${money(d.repaid)}',
                                ].join(' · '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: NColors.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        switch (d.status) {
                          'They Owe Me' => const Chip2.good('Owes me'),
                          'I Owe' => const Chip2.warn('I owe'),
                          _ => const Chip2.quiet('Settled'),
                        },
                        SizedBox(
                          width: 130,
                          child: Text(
                            money(d.net.abs()),
                            textAlign: TextAlign.right,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        Padding(
          padding: EdgeInsets.only(top: 10),
          child: Text(
            'Tap a name to see every entry with them. Edit there to rename '
            'or change opening amounts.',
            style: TextStyle(fontSize: 12, color: NColors.muted),
          ),
        ),
      ],
    );
  }
}

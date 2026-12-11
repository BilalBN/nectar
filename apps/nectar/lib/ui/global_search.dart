// Search everything (⌘F): entries, projects and vendors, understanding
// what you meant. Letter-for-letter matches first.
import 'package:material_ui/material_ui.dart';
import 'package:nectar_core/nectar_core.dart';

import '../state/app_state.dart';
import 'format.dart';
import 'theme.dart';
import 'widgets.dart';

Future<void> showGlobalSearch(BuildContext context, AppState s) =>
    showDialog<void>(
      context: context,
      barrierColor: Colors.black26,
      builder: (_) => _SearchDialog(state: s),
    );

class _SearchDialog extends StatefulWidget {
  const _SearchDialog({required this.state});
  final AppState state;
  @override
  State<_SearchDialog> createState() => _SearchDialogState();
}

class _SearchDialogState extends State<_SearchDialog> {
  final c = TextEditingController();

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  void _openTxn(Txn t) {
    final s = widget.state;
    Navigator.pop(context);
    if (s.businessMode) s.setBusinessMode(false);
    s.go(Section.ledger);
    s.select(t.id);
  }

  void _openBiz(Object o) {
    final s = widget.state;
    Navigator.pop(context);
    if (!s.businessMode) s.setBusinessMode(true);
    switch (o) {
      case Project():
        s.goBiz(BizSection.projects, project: o.id);
      case Vendor():
        s.goBiz(BizSection.vendors, vendor: o.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final q = c.text.trim();
    final txns = q.isEmpty ? null : searchTxns(s.book!, q, today: s.today);
    final biz = q.isEmpty ? null : searchBusiness(s.book!, q, today: s.today);
    final size = MediaQuery.sizeOf(context);

    Widget heading(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 6),
      child: Text(
        t,
        style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: NColors.muted,
        ),
      ),
    );

    Widget txnTile(Hit<Txn> h) {
      final t = h.item;
      final acc = s.book!.account(t.accountId)?.name ?? '';
      return ListTile(
        key: Key('found-${t.id}'),
        dense: true,
        onTap: () => _openTxn(t),
        title: Text(
          t.description.isEmpty ? t.category ?? t.type.label : t.description,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(
          [
            fullDate(t.date),
            acc,
            if (t.category != null) t.category!,
            ...h.why,
          ].join(' · '),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: Text(
          moneyExact(t.amount),
          style: TextStyle(
            fontWeight: FontWeight.w600,
            color: t.type.isInflow ? NColors.accent : null,
          ),
        ),
      );
    }

    Widget bizTile(Hit<Object> h) {
      final o = h.item;
      final (title, sub, icon) = switch (o) {
        Project() => (
          '${o.code} · ${o.name}',
          [o.client, o.company, o.status.label].whereType<String>().join(' · '),
          Icons.work_outline,
        ),
        Vendor() => (o.name, o.services ?? 'Vendor', Icons.groups_outlined),
        _ => ('', '', Icons.circle),
      };
      return ListTile(
        dense: true,
        onTap: () => _openBiz(o),
        leading: Icon(icon, size: 18, color: NColors.biz),
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(
          [sub, ...h.why].where((x) => x.isNotEmpty).join(' · '),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      );
    }

    final children = <Widget>[];
    if (txns != null) {
      final bizAll = [...?biz?.exact, ...?biz?.maybe];
      if (bizAll.isNotEmpty) {
        children
          ..add(heading('Projects and vendors'))
          ..addAll(bizAll.take(5).map(bizTile));
      }
      if (txns.exact.isNotEmpty) {
        children
          ..add(heading('Entries (${txns.exact.length})'))
          ..addAll(txns.exact.take(30).map(txnTile));
      }
      if (txns.maybe.isNotEmpty) {
        children
          ..add(heading('Might be what you meant (${txns.maybe.length})'))
          ..addAll(txns.maybe.take(30).map(txnTile));
      }
      if (children.isEmpty) {
        children.add(
          const Padding(
            padding: EdgeInsets.all(24),
            child: EmptyNote('Nothing found. Try fewer words.'),
          ),
        );
      }
    }

    return Dialog(
      alignment: const Alignment(0, -0.6),
      insetPadding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 640,
          maxHeight: size.height * 0.75,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 6),
              child: TextField(
                key: const Key('globalSearch'),
                controller: c,
                autofocus: true,
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) {
                  final first =
                      txns?.exact.firstOrNull ?? txns?.maybe.firstOrNull;
                  if (first != null) _openTxn(first.item);
                },
                decoration: const InputDecoration(
                  hintText:
                      'Search: lunch, 10k mahesh, hostinger nov, over 5k lent',
                  prefixIcon: Icon(Icons.search),
                ),
              ),
            ),
            if (txns != null && txns.query.understood.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 2, 16, 4),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final u in txns.query.understood)
                      InputChip(
                        label: Text(u.label),
                        avatar: const Icon(Icons.auto_awesome, size: 14),
                        onDeleted: () =>
                            setState(() => c.text = withoutPart(c.text, u)),
                      ),
                  ],
                ),
              ),
            if (q.isEmpty)
              const Padding(
                padding: EdgeInsets.fromLTRB(18, 6, 18, 18),
                child: Text(
                  'Type a name, a word, an amount (10k, over 5k) or a date '
                  '(nov, 2 dec, last month). Close spellings and related '
                  'words are found too; quotes find exact phrases.',
                  style: TextStyle(fontSize: 13, color: NColors.muted),
                ),
              )
            else
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.only(bottom: 10),
                  children: children,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

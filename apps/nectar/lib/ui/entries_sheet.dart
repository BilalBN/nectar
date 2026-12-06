import 'package:material_ui/material_ui.dart';
import 'package:nectar_core/nectar_core.dart';

import '../state/app_state.dart';
import 'form_sheet.dart';
import 'format.dart';
import 'theme.dart';
import 'txn_row.dart';

/// A list of entries, e.g. one category's spending. With [canMove] you can
/// tick entries and move them to another category.
Future<void> showEntries(
  BuildContext context,
  AppState state, {
  required String title,
  required List<Txn> txns,
  String? subtitle,
  bool canMove = false,
}) => showFormSheet<void>(
  context,
  _EntriesSheet(
    state: state,
    title: title,
    subtitle: subtitle,
    txns: txns,
    canMove: canMove,
  ),
  maxWidth: 640,
);

class _EntriesSheet extends StatefulWidget {
  const _EntriesSheet({
    required this.state,
    required this.title,
    required this.txns,
    this.subtitle,
    this.canMove = false,
  });
  final AppState state;
  final String title;
  final String? subtitle;
  final List<Txn> txns;
  final bool canMove;

  @override
  State<_EntriesSheet> createState() => _EntriesSheetState();
}

class _EntriesSheetState extends State<_EntriesSheet> {
  final picked = <String>{};
  late final txns = [...widget.txns]..sort((a, b) => b.date.compareTo(a.date));

  Future<void> move() async {
    final cats = [for (final c in widget.state.book!.categories) c.name];
    final to = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text('Move ${picked.length} to'),
        children: [
          for (final c in cats)
            SimpleDialogOption(
              onPressed: () => Navigator.of(ctx).pop(c),
              child: Text(c),
            ),
        ],
      ),
    );
    if (to == null) return;
    await widget.state.moveToCategory(picked, to);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final total = txns.fold<Paise>(
      0,
      (s, t) => s + (t.type == TxnType.refund ? -t.amount : t.amount),
    );
    return FormSheet(
      title: widget.title,
      subtitle:
          widget.subtitle ?? '${txns.length} entries · ${moneyExact(total)}',
      fields: [
        if (txns.isEmpty)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              'Nothing here.',
              style: TextStyle(color: NColors.muted),
            ),
          ),
        for (final t in txns)
          Row(
            children: [
              if (widget.canMove)
                Checkbox(
                  value: picked.contains(t.id),
                  onChanged: (v) => setState(
                    () => v == true ? picked.add(t.id) : picked.remove(t.id),
                  ),
                ),
              Expanded(
                child: TxnRow(
                  txn: t,
                  book: widget.state.book!,
                  showDate: true,
                  onTap: widget.canMove
                      ? () => setState(
                          () => picked.contains(t.id)
                              ? picked.remove(t.id)
                              : picked.add(t.id),
                        )
                      : null,
                ),
              ),
            ],
          ),
      ],
      actions: [
        if (widget.canMove && txns.isNotEmpty)
          TextButton(
            onPressed: () => setState(
              () => picked.length == txns.length
                  ? picked.clear()
                  : picked.addAll(txns.map((t) => t.id)),
            ),
            child: Text(
              picked.length == txns.length ? 'Untick all' : 'Tick all',
            ),
          ),
        if (widget.canMove)
          FilledButton(
            onPressed: picked.isEmpty ? null : move,
            child: Text('Move ${picked.length}…'),
          )
        else
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Done'),
          ),
      ],
    );
  }
}

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nectar_core/nectar_core.dart';

import '../../platform/statement_file.dart';
import '../../state/app_state.dart';
import '../entry_editor.dart';
import '../form_sheet.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets.dart';

/// Pick a statement for [account], read it, and open the comparison.
Future<void> checkStatement(
  BuildContext context,
  AppState state,
  Account account,
) async {
  final file = await openFile(
    acceptedTypeGroups: const [
      XTypeGroup(
        label: 'Statements',
        extensions: ['pdf', 'xlsx', 'csv', 'xls', 'txt'],
        uniformTypeIdentifiers: [
          'com.adobe.pdf',
          'org.openxmlformats.spreadsheetml.sheet',
          'public.comma-separated-values-text',
          'public.plain-text',
          'com.microsoft.excel.xls',
        ],
      ),
    ],
  );
  if (file == null || !context.mounted) return;
  final bytes = await file.readAsBytes();
  if (!context.mounted) return;

  StatementSource src;
  try {
    src = await openStatement(
      file.name,
      bytes,
      askPassword: (retry) => _askPassword(context, retry),
    );
  } on WrongPassword {
    return;
  } catch (e) {
    if (context.mounted) showMessage(context, '$e');
    return;
  }
  if (!context.mounted) return;

  ReadStatement? st;
  while (st == null) {
    try {
      st = readStatement(src, state.book!.layouts);
    } on StatementReadError catch (e) {
      if (e.headers == null || !context.mounted) {
        if (context.mounted) showMessage(context, e.message);
        return;
      }
      // Couldn't tell the columns apart: you set them once for this bank.
      final layout = await showFormSheet<StatementLayout>(
        context,
        _LayoutSheet(headers: e.headers!, guess: e.roles!),
      );
      if (layout == null) return;
      await state.saveLayout(layout);
    }
  }
  if (!context.mounted) return;
  final read = st;
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => StatementPage(
        state: state,
        account: account,
        statement: read,
        fileName: file.name,
      ),
    ),
  );
}

Future<String?> _askPassword(BuildContext context, bool retry) {
  final c = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('This PDF has a password'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (retry)
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text(
                'That password didn\'t open it. Try again.',
                style: TextStyle(color: NColors.danger),
              ),
            ),
          TextField(
            controller: c,
            autofocus: true,
            obscureText: true,
            decoration: const InputDecoration(labelText: 'Password'),
            onSubmitted: (v) => Navigator.of(ctx).pop(v),
          ),
          const SizedBox(height: 8),
          const Text(
            'Used only to open the file here. Nectar doesn\'t keep it.',
            style: TextStyle(fontSize: 12, color: NColors.muted),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(c.text),
          child: const Text('Open'),
        ),
      ],
    ),
  );
}

/// Set what each column is, once per bank.
class _LayoutSheet extends StatefulWidget {
  const _LayoutSheet({required this.headers, required this.guess});
  final List<String> headers;
  final List<ColumnRole> guess;

  @override
  State<_LayoutSheet> createState() => _LayoutSheetState();
}

class _LayoutSheetState extends State<_LayoutSheet> {
  late final roles = List.of(widget.guess);

  @override
  Widget build(BuildContext context) => FormSheet(
    title: 'Which column is which?',
    subtitle:
        'Nectar couldn\'t tell on its own. Set them once and it will remember '
        'this bank\'s layout.',
    fields: [
      for (var i = 0; i < widget.headers.length; i++)
        LabeledPicker<ColumnRole>(
          label: widget.headers[i].isEmpty
              ? 'Column ${i + 1}'
              : widget.headers[i],
          value: roles[i],
          items: {for (final r in ColumnRole.values) r: r.label},
          onChanged: (v) => setState(() => roles[i] = v),
        ),
    ],
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () => Navigator.of(context).pop(
          StatementLayout(
            signature: layoutSignature(widget.headers),
            roles: roles,
          ),
        ),
        child: const Text('Read the statement'),
      ),
    ],
  );
}

/// What a finding became after you looked at it.
enum _Done { added, updated, deleted, kept, skipped }

/// The comparison: what matches, what's missing, and the fixes to approve.
class StatementPage extends StatefulWidget {
  const StatementPage({
    super.key,
    required this.state,
    required this.account,
    required this.statement,
    required this.fileName,
  });

  final AppState state;
  final Account account;
  final ReadStatement statement;
  final String fileName;

  @override
  State<StatementPage> createState() => _StatementPageState();
}

class _StatementPageState extends State<StatementPage> {
  late StatementReconciliation r = reconcile(
    widget.state.book!,
    widget.account.id,
    widget.statement,
  );
  final done = <Finding, _Done>{};
  var openingFixed = false;
  var balanceSaved = false;

  AppState get s => widget.state;

  Future<void> add(Finding f, {bool edit = false}) async {
    final d = f.suggestion!;
    if (edit || !d.isComplete) {
      final saved = await EntryEditor.show(
        context,
        state: s,
        draft: d,
        title: 'Add from statement',
        heard: f.line!.narration,
        saveLabel: 'Add entry',
        onSave: (d) async {
          final (t, issues) = s.book!.entryFromDraft(d);
          if (t == null) return issues;
          await s.applyStatementFixes(
            add: [t.copyWith(source: TxnSource.statement)],
          );
          return const [];
        },
      );
      if (saved == true) setState(() => done[f] = _Done.added);
      return;
    }
    final (t, _) = s.book!.entryFromDraft(d);
    if (t == null) return add(f, edit: true);
    await s.applyStatementFixes(add: [t.copyWith(source: TxnSource.statement)]);
    setState(() => done[f] = _Done.added);
  }

  /// Adds every complete suggestion in [items]; returns how many need a look.
  Future<int> addAll(List<Finding> items) async {
    final txns = <Txn>[];
    var left = 0;
    for (final f in items) {
      if (done.containsKey(f)) continue;
      final (t, _) = s.book!.entryFromDraft(f.suggestion!);
      if (t == null) {
        left++;
        continue;
      }
      txns.add(t.copyWith(source: TxnSource.statement));
      done[f] = _Done.added;
    }
    if (txns.isNotEmpty) await s.applyStatementFixes(add: txns);
    setState(() {});
    return left;
  }

  Future<void> useStatementAmount(Finding f) async {
    await s.applyStatementFixes(
      update: [f.txn!.copyWith(amount: f.line!.amount.abs())],
    );
    setState(() => done[f] = _Done.updated);
  }

  Future<void> delete(Finding f) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete this entry?'),
        content: Text(
          '${f.txn!.description}, ${moneyExact(f.txn!.amount)} on '
          '${fullDate(f.txn!.date)}. It isn\'t on the statement.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Keep'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: NColors.danger),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await s.applyStatementFixes(delete: [f.txn!.id]);
    setState(() => done[f] = _Done.deleted);
  }

  @override
  Widget build(BuildContext context) {
    final st = widget.statement;
    final narrow = isNarrow(context);
    final missing = r.of(FindingKind.missing).toList();
    final differs = r.of(FindingKind.amountDiffers).toList();
    final extra = r.of(FindingKind.extra).toList();
    final matched = r.of(FindingKind.matched).length;

    // Repeats grouped: "Indian Clearing Corp" × 40.
    final groups = <String, List<Finding>>{};
    for (final f in missing) {
      (groups[cleanNarration(f.line!.narration)] ??= []).add(f);
    }
    final ordered = groups.entries.toList()
      ..sort((a, b) => b.value.length.compareTo(a.value.length));

    final remaining =
        missing.where((f) => !done.containsKey(f)).length +
        differs.where((f) => !done.containsKey(f)).length +
        extra.where((f) => !done.containsKey(f)).length;

    return Scaffold(
      appBar: AppBar(
        title: Text('${widget.account.name} statement'),
        backgroundColor: NColors.ground,
      ),
      body: ListView(
        padding: EdgeInsets.all(narrow ? 16 : 24),
        children: [
          Text(
            '${widget.fileName} · ${fullDate(r.from)} to ${fullDate(r.to)}',
            style: const TextStyle(color: NColors.muted),
          ),
          const SizedBox(height: 8),
          _readCheck(st),
          const SizedBox(height: 16),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              for (final (label, value) in [
                (
                  'Statement balance, ${shortDate(r.to)}',
                  r.statementClosing == null
                      ? '-'
                      : moneyExact(r.statementClosing!),
                ),
                (
                  'Nectar balance, ${shortDate(r.to)}',
                  moneyExact(r.nectarClosing),
                ),
                ('Difference', r.gap == null ? '-' : moneyExact(r.gap!)),
              ])
                SizedBox(
                  width: narrow ? double.infinity : 230,
                  child: StatTile(label: label, value: value),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            r.gap == null
                ? ''
                : r.gap == r.explained
                ? 'The items below explain the whole difference. Matched: $matched entries.'
                : 'The items below explain ${moneyExact(r.explained)} of it. Matched: $matched entries.',
            style: const TextStyle(fontSize: 13, color: NColors.muted),
          ),
          if (r.skippedBeforeStart > 0)
            Text(
              '${r.skippedBeforeStart} rows before ${fullDate(s.book!.startDate)} '
              '(your start date) weren\'t compared.',
              style: const TextStyle(fontSize: 13, color: NColors.muted),
            ),
          if (r.openingGap != 0) ...[const SizedBox(height: 16), _opening()],
          if (missing.isNotEmpty) ...[
            const SizedBox(height: 20),
            _sectionHeader(
              'On the statement, not in Nectar',
              '${missing.length} rows. Check each suggestion before adding.',
              action: missing.every(done.containsKey)
                  ? null
                  : TextButton(
                      onPressed: () async {
                        final left = await addAll(missing);
                        if (context.mounted && left > 0) {
                          showMessage(
                            context,
                            '$left need details first: tap Edit on them.',
                          );
                        }
                      },
                      child: const Text('Add all that are ready'),
                    ),
            ),
            for (final g in ordered) _missingGroup(g.key, g.value),
          ],
          if (differs.isNotEmpty) ...[
            const SizedBox(height: 20),
            _sectionHeader(
              'Different amounts',
              'Same payment, but the amount in Nectar isn\'t the bank\'s.',
            ),
            Panel(
              padding: EdgeInsets.zero,
              child: Column(
                children: [for (final f in differs) _differsRow(f)],
              ),
            ),
          ],
          if (extra.isNotEmpty) ...[
            const SizedBox(height: 20),
            _sectionHeader(
              'In Nectar, not on the statement',
              'Maybe a different account or date, or it never went through.',
            ),
            Panel(
              padding: EdgeInsets.zero,
              child: Column(children: [for (final f in extra) _extraRow(f)]),
            ),
          ],
          const SizedBox(height: 20),
          Panel(
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    remaining == 0
                        ? 'All looked at. Save the bank\'s balance so Accounts can show whether Nectar agrees.'
                        : '$remaining still to look at. You can come back to this statement any time.',
                  ),
                ),
                if (r.statementClosing != null)
                  FilledButton.tonal(
                    onPressed: balanceSaved
                        ? null
                        : () async {
                            final closing = r.statementClosing!;
                            await s.applyStatementFixes(
                              actual: (
                                accountId: widget.account.id,
                                amount: widget.account.isCard
                                    ? -closing
                                    : closing,
                                asOf: r.to,
                              ),
                            );
                            setState(() => balanceSaved = true);
                          },
                    child: Text(
                      balanceSaved ? 'Balance saved' : 'Save bank balance',
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _readCheck(ReadStatement st) {
    final good = st.addsUp;
    return Panel(
      color: good ? NColors.accentTint : NColors.warnTint,
      borderColor: good ? NColors.accentTint : NColors.warnBorder,
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          Icon(
            good ? Icons.verified_outlined : Icons.warning_amber_rounded,
            color: good ? NColors.accent : NColors.warn,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              good
                  ? 'Read ${st.lines.length} rows, and every running balance checks out.'
                  : st.hasBalance
                  ? 'Read ${st.lines.length} rows, but ${st.brokenRows.length} don\'t agree with the running balance '
                        '(first on ${fullDate(st.lines[st.brokenRows.first].date)}). Check those against the PDF.'
                  : 'Read ${st.lines.length} rows. ${st.warnings.join(' ')}',
              style: TextStyle(color: good ? NColors.accentDark : NColors.warn),
            ),
          ),
        ],
      ),
    );
  }

  Widget _opening() {
    final a = widget.account;
    final target = r.statementOpening!;
    return Panel(
      color: NColors.warnTint,
      borderColor: NColors.warnBorder,
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Opening balance on ${fullDate(s.book!.startDate)}: the statement says '
              '${moneyExact(target)}, Nectar has ${moneyExact(r.nectarOpening!)} '
              '(${moneyExact(r.openingGap.abs())} ${r.openingGap > 0 ? 'less' : 'more'}).',
            ),
          ),
          const SizedBox(width: 12),
          FilledButton.tonal(
            onPressed: openingFixed
                ? null
                : () async {
                    await s.applyStatementFixes(
                      opening: (
                        accountId: a.id,
                        opening: a.isCard ? -target : target,
                      ),
                    );
                    setState(() => openingFixed = true);
                  },
            child: Text(openingFixed ? 'Fixed' : 'Use statement\'s'),
          ),
        ],
      ),
    );
  }

  Widget _sectionHeader(String title, String sub, {Widget? action}) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                sub,
                style: const TextStyle(fontSize: 12, color: NColors.muted),
              ),
            ],
          ),
        ),
        ?action,
      ],
    ),
  );

  Widget _missingGroup(String name, List<Finding> items) {
    final total = items.fold<Paise>(0, (s, f) => s + f.line!.amount);
    final open = items.where((f) => !done.containsKey(f)).toList();
    final rows = [for (final f in items) _missingRow(f)];
    if (items.length < 3) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Panel(
          padding: EdgeInsets.zero,
          child: Column(children: rows),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Panel(
        padding: EdgeInsets.zero,
        child: ExpansionTile(
          shape: const Border(),
          title: Text('$name × ${items.length}'),
          subtitle: Text(
            '${moneyExact(total)} in total · ${open.length} to look at',
            style: const TextStyle(fontSize: 12, color: NColors.muted),
          ),
          trailing: open.isEmpty
              ? const Icon(Icons.check, color: NColors.accent)
              : Wrap(
                  spacing: 4,
                  children: [
                    TextButton(
                      onPressed: () => setState(() {
                        for (final f in open) {
                          done[f] = _Done.skipped;
                        }
                      }),
                      child: const Text('Skip all'),
                    ),
                    FilledButton.tonal(
                      onPressed: () => addAll(open),
                      child: const Text('Add all'),
                    ),
                  ],
                ),
          children: rows,
        ),
      ),
    );
  }

  Widget _status(_Done d) => Chip2.quiet(switch (d) {
    _Done.added => 'Added',
    _Done.updated => 'Updated',
    _Done.deleted => 'Deleted',
    _Done.kept => 'Kept',
    _Done.skipped => 'Skipped',
  });

  Widget _row({
    required DateTime date,
    required String title,
    required String detail,
    required Paise amount,
    required List<Widget> actions,
    _Done? state,
  }) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    decoration: const BoxDecoration(
      border: Border(bottom: BorderSide(color: NColors.rule)),
    ),
    child: Row(
      children: [
        SizedBox(
          width: 56,
          child: Text(
            shortDate(date),
            style: const TextStyle(fontSize: 12, color: NColors.muted),
          ),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
              Text(
                detail,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, color: NColors.muted),
              ),
            ],
          ),
        ),
        SizedBox(
          width: 110,
          child: Text(
            moneyExact(amount),
            textAlign: TextAlign.right,
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: amount > 0 ? NColors.accent : NColors.ink,
            ),
          ),
        ),
        const SizedBox(width: 8),
        if (state != null) _status(state) else ...actions,
      ],
    ),
  );

  Widget _missingRow(Finding f) {
    final d = f.suggestion!;
    final b = s.book!;
    final other = d.type == TxnType.transfer
        ? b
              .account(
                d.accountId == widget.account.id ? d.toAccountId : d.accountId,
              )
              ?.name
        : null;
    final what = [
      d.type.label,
      if (other != null)
        (d.accountId == widget.account.id ? 'to $other' : 'from $other'),
      ?d.category,
      if (d.type != TxnType.transfer) ?d.entity,
    ].join(' · ');
    return _row(
      date: f.line!.date,
      title: d.description,
      detail: '$what\n${f.line!.narration}',
      amount: f.line!.amount,
      state: done[f],
      actions: [
        TextButton(
          onPressed: () => setState(() => done[f] = _Done.skipped),
          child: const Text('Skip'),
        ),
        TextButton(
          onPressed: () => add(f, edit: true),
          child: const Text('Edit'),
        ),
        FilledButton.tonal(
          onPressed: () => add(f),
          child: Text(d.isComplete ? 'Add' : 'Add…'),
        ),
      ],
    );
  }

  Widget _differsRow(Finding f) => _row(
    date: f.line!.date,
    title: f.txn!.description,
    detail:
        'Nectar ${moneyExact(f.txn!.amount)}, statement ${moneyExact(f.line!.amount.abs())}\n${f.line!.narration}',
    amount: f.line!.amount,
    state: done[f],
    actions: [
      TextButton(
        onPressed: () => setState(() => done[f] = _Done.kept),
        child: const Text('Keep'),
      ),
      FilledButton.tonal(
        onPressed: () => useStatementAmount(f),
        child: const Text('Use statement\'s'),
      ),
    ],
  );

  Widget _extraRow(Finding f) {
    final t = f.txn!;
    final signed = t.accountId == widget.account.id && t.type.isOutflow
        ? -t.amount
        : t.amount;
    return _row(
      date: t.date,
      title: t.description,
      detail: [t.type.label, ?t.category].join(' · '),
      amount: signed,
      state: done[f],
      actions: [
        TextButton(
          onPressed: () => setState(() => done[f] = _Done.kept),
          child: const Text('Keep'),
        ),
        TextButton(
          style: TextButton.styleFrom(foregroundColor: NColors.danger),
          onPressed: () => delete(f),
          child: const Text('Delete'),
        ),
      ],
    );
  }
}

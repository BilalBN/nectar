import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nectar_core/nectar_core.dart';

import '../../platform/statement_file.dart';
import '../../platform/statement_passwords.dart';
import '../../state/app_state.dart';
import '../entry_editor.dart';
import '../form_sheet.dart';
import '../format.dart';
import '../theme.dart';
import '../widgets.dart';

/// Pick a statement for [account], read it, and open the comparison.
/// With no [account], the statement's card number (or saved password)
/// picks it, or you do.
Future<void> checkStatement(
  BuildContext context,
  AppState state,
  Account? account,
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
  await checkStatementFile(context, state, account, file.name, bytes);
}

/// Read a statement file you already have (shared into Nectar, say) and
/// open the comparison. With no [account], the statement's card or account
/// number picks it, or you do.
Future<void> checkStatementFile(
  BuildContext context,
  AppState state,
  Account? account,
  String name,
  Uint8List bytes, {
  OpenedStatement? opened,
}) async {
  OpenedStatement o;
  try {
    o =
        opened ??
        await openWithSavedPasswords(
          name,
          bytes,
          account: account,
          ask: (retry) => _askPassword(context, retry),
        );
  } on WrongPassword {
    return;
  } catch (e) {
    if (context.mounted) showMessage(context, '$e');
    return;
  }
  if (!context.mounted) return;
  final src = o.source;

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
  final acct = account ?? await _accountFor(context, state, read, o.passwordOf);
  if (acct == null || !context.mounted) return;
  // A password you typed with "Remember" ticked: kept for this account.
  if (o.typed != null && o.remember) {
    await StatementPasswords.instance.save(acct.id, o.typed!);
  }
  if (!context.mounted) return;
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => StatementPage(
        state: state,
        account: acct,
        statement: read,
        fileName: name,
      ),
    ),
  );
}

/// The account a statement is for: the one whose last 4 digits it shows,
/// or the one you pick (cards first for a card statement).
Future<Account?> _accountFor(
  BuildContext context,
  AppState state,
  ReadStatement st,
  String? passwordOf,
) async {
  final live = state.book!.accounts.where((a) => !a.archived).toList();
  final last4 = st.last4;
  if (last4 != null) {
    final hit = live.where((a) => a.last4 == last4).toList();
    if (hit.length == 1) return hit.single;
  }
  // Opened with the password saved for an account: that one (unless the
  // statement shows a different card number).
  final byPassword = live.where((a) => a.id == passwordOf).firstOrNull;
  if (byPassword != null &&
      (last4 == null ||
          byPassword.last4 == null ||
          byPassword.last4 == last4)) {
    return byPassword;
  }
  live.sort((a, b) {
    if (a.isCard != b.isCard) return (a.isCard == st.isCard) ? -1 : 1;
    return a.name.compareTo(b.name);
  });
  return showDialog<Account>(
    context: context,
    builder: (ctx) => SimpleDialog(
      key: const Key('statementAccount'),
      title: Text(
        last4 == null
            ? 'Which account is this statement for?'
            : 'Which account ends in $last4?',
      ),
      children: [
        for (final a in live)
          SimpleDialogOption(
            key: Key('statementFor-${a.id}'),
            onPressed: () => Navigator.of(ctx).pop(a),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Text(a.name),
            ),
          ),
      ],
    ),
  );
}

Future<(String, bool)?> _askPassword(BuildContext context, bool retry) {
  final c = TextEditingController();
  var remember = true;
  return showDialog<(String, bool)>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => AlertDialog(
        key: const Key('statementPassword'),
        title: const Text('This PDF has a password'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (retry)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  'That password didn\'t open it. Try again.',
                  style: TextStyle(color: NColors.danger),
                ),
              ),
            TextField(
              key: const Key('statementPasswordField'),
              controller: c,
              autofocus: true,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Password'),
              onSubmitted: (v) => Navigator.of(ctx).pop((v, remember)),
            ),
            const SizedBox(height: 4),
            CheckboxListTile(
              key: const Key('rememberPassword'),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: remember,
              onChanged: (v) => set(() => remember = v ?? false),
              title: const Text('Remember for this card'),
              subtitle: Text(
                'Banks use the same password every month. Kept only on '
                'this device, never synced or backed up.',
                style: TextStyle(fontSize: 12, color: NColors.muted),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('openWithPassword'),
            onPressed: () => Navigator.of(ctx).pop((c.text, remember)),
            child: const Text('Open'),
          ),
        ],
      ),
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
enum _Done { added, updated, deleted, kept, skipped, moved }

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
  late StatementReconciliation r = _compare();
  final done = <Finding, _Done>{};
  var openingFixed = false;
  var balanceSaved = false;
  var showSplits = false;

  AppState get s => widget.state;
  Account get account => s.book!.account(widget.account.id) ?? widget.account;

  StatementReconciliation _compare() =>
      reconcile(s.book!, widget.account.id, widget.statement);

  /// Compares again after a setting changed (your name, the account).
  void _again() => setState(() {
    r = _compare();
    done.clear();
  });

  // ------------------------------------------------------------- actions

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
        attachNew: true,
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

  /// The entry sits on another account: move it to this one.
  Future<void> moveHere(Finding f) async {
    final t = f.elsewhere!;
    final from = t.accountId;
    final here = widget.account.id;
    final moved = t.type == TxnType.transfer && t.toAccountId != null
        ? (f.line!.amount > 0
              ? t.copyWith(toAccountId: here)
              : t.copyWith(accountId: here))
        : t.copyWith(accountId: here);
    if (moved.accountId == moved.toAccountId) return;
    await s.applyStatementFixes(update: [moved]);
    setState(() => done[f] = _Done.moved);
    if (mounted) {
      showMessage(
        context,
        'Moved from ${s.book!.account(from)?.name ?? 'the other account'}.',
      );
    }
  }

  /// One entry for what the bank shows beyond Nectar, for a month of SIPs.
  Future<void> addInvestmentDifference(Finding f) async {
    final diff = -f.effect; // bank paid more than Nectar has
    final last = f.lines
        .map((l) => l.date)
        .reduce((a, b) => a.isAfter(b) ? a : b);
    await s.applyStatementFixes(
      add: [
        Txn(
          id: newId(),
          date: dateOnly(last),
          type: diff > 0 ? TxnType.expense : TxnType.refund,
          amount: diff.abs(),
          accountId: widget.account.id,
          description:
              'SIP and investments (bank, ${f.label!.split(', ').last})',
          category: 'Investment and SIP',
          entity: 'Personal',
          notes:
              'Difference between the bank\'s ${f.lines.length} rows and '
              'the ${f.txns.length} entries in Nectar',
          source: TxnSource.statement,
        ),
      ],
    );
    setState(() => done[f] = _Done.added);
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

  // ---------------------------------------------------------------- page

  @override
  Widget build(BuildContext context) {
    final st = widget.statement;
    final narrow = isNarrow(context);
    final all = r.of(FindingKind.missing).toList();
    final elsewhere = all.where((f) => f.elsewhere != null).toList();
    final missing = all.where((f) => f.elsewhere == null).toList();
    final differs = r.of(FindingKind.amountDiffers).toList();
    final extra = r.of(FindingKind.extra).toList();
    final groups = r.of(FindingKind.group).toList();
    final splits = r.of(FindingKind.split).toList();
    final matched =
        r.of(FindingKind.matched).length +
        splits.length +
        r.of(FindingKind.combined).length;

    // Repeats together: "Ziyans Cafe" × 3.
    final byName = <String, List<Finding>>{};
    for (final f in missing) {
      (byName[f.suggestion!.description] ??= []).add(f);
    }
    final ordered = byName.entries.toList()
      ..sort((a, b) {
        final c = b.value.length.compareTo(a.value.length);
        return c != 0
            ? c
            : a.value.first.line!.date.compareTo(b.value.first.line!.date);
      });

    bool open(Finding f) =>
        !done.containsKey(f) && !(f.kind == FindingKind.group && f.effect == 0);
    final remaining = [
      ...all,
      ...differs,
      ...extra,
      ...groups,
    ].where(open).length;

    Paise sum(Iterable<Finding> fs) => fs.fold(0, (a, f) => a + f.effect);

    return Scaffold(
      appBar: AppBar(
        title: Text('${account.name} statement'),
        backgroundColor: NColors.ground,
      ),
      body: ListView(
        padding: EdgeInsets.all(narrow ? 16 : 24),
        children: [
          Text(
            '${widget.fileName} · ${fullDate(r.from)} to ${fullDate(r.to)}',
            style: TextStyle(color: NColors.muted),
          ),
          const SizedBox(height: 8),
          _readCheck(st),
          ?_accountCheck(st),
          ?_ownerCheck(st),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (context, c) {
              final w = c.maxWidth > 700 ? (c.maxWidth - 24) / 3 : c.maxWidth;
              return Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  for (final (label, value, warn)
                      in st.isCard
                          // A card statement has no running balance: show what
                          // it says you spent and paid instead.
                          ? [
                              (
                                'Spent, by the statement',
                                moneyExact(st.totalOut),
                                false,
                              ),
                              (
                                'Paid or refunded',
                                moneyExact(st.totalIn),
                                false,
                              ),
                              (
                                'Nectar balance, ${shortDate(r.to)}',
                                moneyExact(r.nectarClosing),
                                false,
                              ),
                            ]
                          : [
                              (
                                'Bank balance, ${shortDate(r.to)}',
                                r.statementClosing == null
                                    ? '-'
                                    : moneyExact(r.statementClosing!),
                                false,
                              ),
                              (
                                'Nectar balance, ${shortDate(r.to)}',
                                moneyExact(r.nectarClosing),
                                false,
                              ),
                              (
                                'Difference',
                                r.gap == null ? '-' : moneyExact(r.gap!),
                                (r.gap ?? 0) != 0,
                              ),
                            ])
                    SizedBox(
                      width: w,
                      child: StatTile(label: label, value: value, warn: warn),
                    ),
                ],
              );
            },
          ),
          const SizedBox(height: 12),
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  r.gap == null
                      ? 'What Nectar found'
                      : r.gap == r.explained
                      ? 'Where the difference comes from (all of it)'
                      : 'Where the difference comes from '
                            '(${moneyExact(r.explained)} of ${moneyExact(r.gap!)})',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 6),
                for (final (label, n, amt) in [
                  ('Matched', matched, 0),
                  (
                    'On another account in Nectar',
                    elsewhere.length,
                    sum(elsewhere),
                  ),
                  ('Investments, by month', groups.length, sum(groups)),
                  ('Not in Nectar yet', missing.length, sum(missing)),
                  ('Different amounts', differs.length, sum(differs)),
                  ('In Nectar, not on the statement', extra.length, sum(extra)),
                  if (r.openingGap != 0) ('Opening balance', 1, r.openingGap),
                ])
                  _summaryLine(label, n, amt),
              ],
            ),
          ),
          if (r.skippedBeforeStart > 0)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                '${r.skippedBeforeStart} rows before ${fullDate(s.book!.startDate)} '
                '(your start date) weren\'t compared.',
                style: TextStyle(fontSize: 12, color: NColors.muted),
              ),
            ),
          if (r.openingGap != 0) ...[const SizedBox(height: 16), _opening()],
          if (elsewhere.isNotEmpty) ...[
            _sectionHeader(
              'On another account in Nectar',
              'The same payment is in Nectar, but on a different account. '
                  'Move it here rather than adding it twice.',
            ),
            _list([for (final f in elsewhere) _elsewhereRow(f)]),
          ],
          if (groups.isNotEmpty) ...[
            _sectionHeader(
              'Investments, by month',
              'SIP autopays and refunds are many small rows; compared here as '
                  'one total a month.',
            ),
            for (final g in groups) _groupCard(g),
          ],
          if (missing.isNotEmpty) ...[
            _sectionHeader(
              'Not in Nectar yet',
              '${missing.length} rows. Check each suggestion before adding.',
              action: missing.every(done.containsKey)
                  ? null
                  : OutlinedButton(
                      key: const Key('addAllReady'),
                      onPressed: () async {
                        final left = await addAll(missing);
                        if (context.mounted && left > 0) {
                          showMessage(
                            context,
                            '$left need details first: tap them to fill in.',
                          );
                        }
                      },
                      child: const Text('Add all that are ready'),
                    ),
            ),
            for (final g in ordered.where((g) => g.value.length >= 3))
              _missingGroup(g.key, g.value),
            _list([
              for (final f in [
                for (final g in ordered.where((g) => g.value.length < 3))
                  ...g.value,
              ]..sort((a, b) => a.line!.date.compareTo(b.line!.date)))
                _missingRow(f),
            ]),
          ],
          if (differs.isNotEmpty) ...[
            _sectionHeader(
              'Different amounts',
              'Same payment, but the amount in Nectar isn\'t the bank\'s.',
            ),
            _list([for (final f in differs) _differsRow(f)]),
          ],
          if (extra.isNotEmpty) ...[
            _sectionHeader(
              'In Nectar, not on the statement',
              'Maybe a different account or date, or it never went through.',
            ),
            _list([for (final f in extra) _extraRow(f)]),
          ],
          if (splits.isNotEmpty) ...[
            _sectionHeader(
              'Paid in parts',
              '${splits.length} Nectar ${splits.length == 1 ? 'entry was' : 'entries were'} '
                  'paid as several bank rows. Nothing to do.',
              action: TextButton(
                onPressed: () => setState(() => showSplits = !showSplits),
                child: Text(showSplits ? 'Hide' : 'Show'),
              ),
            ),
            if (showSplits) _list([for (final f in splits) _splitRow(f)]),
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
                                amount: account.isCard ? -closing : closing,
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

  Widget _summaryLine(String label, int n, Paise amount) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      children: [
        SizedBox(
          width: 36,
          child: Text(
            '$n',
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: n == 0 ? NColors.muted : NColors.ink,
            ),
          ),
        ),
        Expanded(
          child: Text(
            label,
            style: TextStyle(color: n == 0 ? NColors.muted : NColors.ink),
          ),
        ),
        Text(
          amount == 0 ? '' : moneyExact(amount),
          style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
        ),
      ],
    ),
  );

  Widget _readCheck(ReadStatement st) {
    final good = st.addsUp;
    return _banner(
      good: good,
      icon: good ? Icons.verified_outlined : Icons.warning_amber_rounded,
      text: good && st.totalsChecked
          ? 'Read ${st.lines.length} rows: ${moneyExact(st.totalOut)} spent and '
                '${moneyExact(st.totalIn)} paid or refunded, the same totals '
                'the statement shows.'
          : good
          ? 'Read ${st.lines.length} rows, and every running balance checks out.'
          : st.hasBalance
          ? 'Read ${st.lines.length} rows, but ${st.brokenRows.length} don\'t agree with the running balance '
                '(first on ${fullDate(st.lines[st.brokenRows.first].date)}). Check those against the PDF.'
          : 'Read ${st.lines.length} rows. ${st.warnings.join(' ')}',
    );
  }

  /// The statement's account number against the account you picked.
  Widget? _accountCheck(ReadStatement st) {
    final last4 = st.last4;
    if (last4 == null) return null;
    final a = account;
    final owner = s.book!.accounts
        .where((x) => x.last4 == last4 && !x.archived)
        .firstOrNull;
    if (a.last4 == last4) {
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Text(
          'Account ending $last4: matches ${a.name}.',
          style: TextStyle(fontSize: 12, color: NColors.muted),
        ),
      );
    }
    if (owner != null && owner.id != a.id) {
      return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: _banner(
          good: false,
          icon: Icons.error_outline,
          text:
              'This statement is for the account ending $last4, which is '
              '${owner.name}, not ${a.name}.',
          action: FilledButton.tonal(
            onPressed: () => Navigator.of(context).pushReplacement(
              MaterialPageRoute<void>(
                builder: (_) => StatementPage(
                  state: s,
                  account: owner,
                  statement: widget.statement,
                  fileName: widget.fileName,
                ),
              ),
            ),
            child: Text('Check ${owner.name}'),
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: _banner(
        good: a.last4 == null,
        icon: Icons.info_outline,
        text: a.last4 == null
            ? 'This statement is for the account ending $last4. Save that on '
                  '${a.name}, so Nectar can tell your accounts apart?'
            : 'This statement is for the account ending $last4, but ${a.name} '
                  'ends in ${a.last4}. Check you picked the right account.',
        action: FilledButton.tonal(
          key: const Key('saveLast4'),
          onPressed: () async {
            await s.saveAccount(a.copyWith(last4: last4));
            setState(() {});
          },
          child: Text(a.last4 == null ? 'Save $last4' : 'It is: use $last4'),
        ),
      ),
    );
  }

  /// "MR BILAL BIN NAZAR" on the statement: use it to spot money moving
  /// between your own accounts.
  Widget? _ownerCheck(ReadStatement st) {
    final holder = st.holder;
    if (holder == null) return null;
    final known = s.book!.ownerNames.any(
      (n) => normalizeName(n) == normalizeName(holder),
    );
    if (known) return null;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: _banner(
        good: true,
        icon: Icons.person_outline,
        text:
            'The statement is in the name of ${_title(holder)}. Nectar used '
            'it to spot payments to your own accounts. Remember it for '
            'statements without a name?',
        action: FilledButton.tonal(
          key: const Key('saveOwner'),
          onPressed: () async {
            await s.setOwnerNames([...s.book!.ownerNames, _title(holder)]);
            _again();
          },
          child: const Text('Yes, that\'s me'),
        ),
      ),
    );
  }

  static String _title(String s) => s
      .toLowerCase()
      .split(RegExp(r'\s+'))
      .map((w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1))
      .join(' ');

  Widget _banner({
    required bool good,
    required IconData icon,
    required String text,
    Widget? action,
  }) => Panel(
    color: good ? NColors.accentTint : NColors.warnTint,
    borderColor: good ? NColors.accentTint : NColors.warnBorder,
    padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
    child: Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      runSpacing: 8,
      alignment: WrapAlignment.spaceBetween,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 20, color: good ? NColors.accent : NColors.warn),
            const SizedBox(width: 10),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Text(
                text,
                style: TextStyle(
                  color: good ? NColors.accentDark : NColors.warn,
                ),
              ),
            ),
          ],
        ),
        ?action,
      ],
    ),
  );

  Widget _opening() {
    final a = account;
    final target = r.statementOpening!;
    return _banner(
      good: false,
      icon: Icons.account_balance_outlined,
      text:
          'Opening balance on ${fullDate(s.book!.startDate)}: the statement says '
          '${moneyExact(target)}, Nectar has ${moneyExact(r.nectarOpening!)} '
          '(${moneyExact(r.openingGap.abs())} ${r.openingGap > 0 ? 'less' : 'more'}).',
      action: FilledButton.tonal(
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
    );
  }

  Widget _sectionHeader(String title, String sub, {Widget? action}) => Padding(
    padding: const EdgeInsets.only(top: 24, bottom: 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.end,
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
              const SizedBox(height: 2),
              Text(sub, style: TextStyle(fontSize: 12, color: NColors.muted)),
            ],
          ),
        ),
        ?action,
      ],
    ),
  );

  Widget _list(List<Widget> rows) => rows.isEmpty
      ? const SizedBox.shrink()
      : Panel(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (var i = 0; i < rows.length; i++) ...[
                if (i > 0) Divider(height: 1, color: NColors.rule),
                rows[i],
              ],
            ],
          ),
        );

  Widget _missingGroup(String name, List<Finding> items) {
    final rows = [for (final f in items) _missingRow(f)];
    final total = items.fold<Paise>(0, (s, f) => s + f.line!.amount);
    final open = items.where((f) => !done.containsKey(f)).toList();
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Panel(
        padding: EdgeInsets.zero,
        child: ExpansionTile(
          shape: const Border(),
          collapsedShape: const Border(),
          tilePadding: const EdgeInsets.symmetric(horizontal: 14),
          title: Text(
            '$name × ${items.length}',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          subtitle: Text(
            '${moneyExact(total)} in total · ${open.length} to look at',
            style: TextStyle(fontSize: 12, color: NColors.muted),
          ),
          trailing: open.isEmpty
              ? Icon(Icons.check, color: NColors.accent)
              : _Actions(
                  primary: 'Add all',
                  onPrimary: () => addAll(open),
                  onSkip: () => setState(() {
                    for (final f in open) {
                      done[f] = _Done.skipped;
                    }
                  }),
                ),
          children: [
            Divider(height: 1, color: NColors.rule),
            for (var i = 0; i < rows.length; i++) ...[
              if (i > 0) Divider(height: 1, color: NColors.rule),
              rows[i],
            ],
          ],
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
    _Done.moved => 'Moved here',
  });

  /// Every row has the same shape: date, what it is, the bank's words,
  /// the amount, then the buttons in a column of fixed width.
  Widget _row({
    required DateTime date,
    required String title,
    required List<Widget> tags,
    String? bankText,
    required Paise amount,
    required Widget actions,
    _Done? state,
    VoidCallback? onTap,
  }) {
    final narrow = isNarrow(context);
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w500),
        ),
        if (tags.isNotEmpty) ...[
          const SizedBox(height: 4),
          Wrap(spacing: 6, runSpacing: 4, children: tags),
        ],
        if (bankText != null) ...[
          const SizedBox(height: 4),
          Text(
            bankText,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11, color: NColors.muted),
          ),
        ],
      ],
    );
    final amountText = Text(
      moneyExact(amount),
      textAlign: TextAlign.right,
      style: TextStyle(
        fontWeight: FontWeight.w600,
        color: amount > 0 ? NColors.accent : NColors.ink,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
    final end = state != null ? _status(state) : actions;
    return InkWell(
      onTap: state == null ? onTap : null,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
        child: narrow
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 48,
                        child: Text(
                          shortDate(date),
                          style: TextStyle(fontSize: 12, color: NColors.muted),
                        ),
                      ),
                      Expanded(child: body),
                      const SizedBox(width: 8),
                      amountText,
                    ],
                  ),
                  const SizedBox(height: 6),
                  Align(alignment: Alignment.centerRight, child: end),
                ],
              )
            : Row(
                children: [
                  SizedBox(
                    width: 56,
                    child: Text(
                      shortDate(date),
                      style: TextStyle(fontSize: 12, color: NColors.muted),
                    ),
                  ),
                  Expanded(child: body),
                  const SizedBox(width: 12),
                  SizedBox(width: 120, child: amountText),
                  const SizedBox(width: 16),
                  SizedBox(
                    width: 210,
                    child: Align(alignment: Alignment.centerRight, child: end),
                  ),
                ],
              ),
      ),
    );
  }

  List<Widget> _tagsFor(Draft d) {
    final b = s.book!;
    final other = d.type == TxnType.transfer
        ? (d.accountId == widget.account.id ? d.toAccountId : d.accountId)
        : null;
    return [
      Chip2.info(d.type.label),
      if (d.type == TxnType.transfer)
        other == null
            ? const Chip2.warn('Pick the other account')
            : Chip2.quiet(
                '${d.accountId == widget.account.id ? 'to' : 'from'} '
                '${b.account(other)?.name ?? other}',
              ),
      if (d.category != null) Chip2.quiet(d.category!),
      if (d.type != TxnType.transfer && d.entity != null)
        Chip2.entity(d.entity),
      if (!d.isComplete && d.type != TxnType.transfer)
        const Chip2.warn('Needs details'),
    ];
  }

  Widget _missingRow(Finding f) {
    final d = f.suggestion!;
    return _row(
      date: f.line!.date,
      title: d.description,
      tags: _tagsFor(d),
      bankText: f.line!.narration,
      amount: f.line!.amount,
      state: done[f],
      onTap: () => add(f, edit: true),
      actions: _Actions(
        primary: 'Add',
        onPrimary: () => add(f),
        onEdit: () => add(f, edit: true),
        onSkip: () => setState(() => done[f] = _Done.skipped),
      ),
    );
  }

  Widget _elsewhereRow(Finding f) {
    final t = f.elsewhere!;
    final where = s.book!.account(t.accountId)?.name ?? t.accountId;
    return _row(
      date: f.line!.date,
      title: t.description,
      tags: [
        Chip2.warn('In Nectar on $where'),
        if (t.date != dateOnly(f.line!.date)) Chip2.quiet(shortDate(t.date)),
        if (t.category != null) Chip2.quiet(t.category!),
      ],
      bankText: f.line!.narration,
      amount: f.line!.amount,
      state: done[f],
      actions: _Actions(
        primary: 'Move here',
        onPrimary: () => moveHere(f),
        onEdit: () => add(f, edit: true),
        editTip: 'Add as a new entry instead',
        onSkip: () => setState(() => done[f] = _Done.skipped),
      ),
    );
  }

  Widget _groupCard(Finding g) {
    final diff = g.effect; // + bank has more coming in / less going out
    final settled = diff == 0;
    final st = done[g];
    final nectarOut = -g.nectarTotal;
    final bankNet = -(g.bankOut + g.bankIn);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Panel(
        padding: EdgeInsets.zero,
        child: ExpansionTile(
          shape: const Border(),
          collapsedShape: const Border(),
          tilePadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          title: Row(
            children: [
              Expanded(
                child: Text(
                  g.label!,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              if (settled)
                const Chip2.good('Agrees')
              else
                Chip2.warn('${moneyExact(diff.abs())} apart'),
            ],
          ),
          subtitle: Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Nectar ${moneyExact(nectarOut)} in ${g.txns.length} '
                  '${g.txns.length == 1 ? 'entry' : 'entries'}',
                  style: const TextStyle(fontSize: 13),
                ),
                Text(
                  'Bank paid ${moneyExact(-g.bankOut)}'
                  '${g.bankIn == 0 ? '' : ', got back ${moneyExact(g.bankIn)}'}'
                  ' in ${g.lines.length} rows: net ${moneyExact(bankNet)}',
                  style: const TextStyle(fontSize: 13),
                ),
                if (!settled && st == null) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (bankNet > nectarOut)
                        FilledButton.tonal(
                          onPressed: () => addInvestmentDifference(g),
                          child: Text(
                            'Add ${moneyExact(bankNet - nectarOut)} to Nectar',
                          ),
                        ),
                      OutlinedButton(
                        onPressed: () => setState(() => done[g] = _Done.kept),
                        child: const Text('Leave it'),
                      ),
                    ],
                  ),
                  if (bankNet < nectarOut)
                    Padding(
                      padding: EdgeInsets.only(top: 6),
                      child: Text(
                        'Nectar has more than the bank: an entry may be on the '
                        'wrong month or account. Open the rows to compare.',
                        style: TextStyle(fontSize: 12, color: NColors.muted),
                      ),
                    ),
                ],
                if (st != null) ...[const SizedBox(height: 6), _status(st)],
              ],
            ),
          ),
          children: [
            Divider(height: 1, color: NColors.rule),
            for (final t in g.txns)
              _miniLine(t.date, 'Nectar: ${t.description}', -t.amount),
            for (final l in g.lines)
              _miniLine(l.date, cleanNarration(l.narration), l.amount),
          ],
        ),
      ),
    );
  }

  Widget _miniLine(DateTime d, String text, Paise amount) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
    child: Row(
      children: [
        SizedBox(
          width: 56,
          child: Text(
            shortDate(d),
            style: TextStyle(fontSize: 12, color: NColors.muted),
          ),
        ),
        Expanded(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12),
          ),
        ),
        Text(
          moneyExact(amount),
          style: const TextStyle(
            fontSize: 12,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      ],
    ),
  );

  Widget _differsRow(Finding f) => _row(
    date: f.line!.date,
    title: f.txn!.description,
    tags: [
      Chip2.quiet('Nectar ${moneyExact(f.txn!.amount)}'),
      Chip2.warn('Bank ${moneyExact(f.line!.amount.abs())}'),
    ],
    bankText: f.line!.narration,
    amount: f.line!.amount,
    state: done[f],
    actions: _Actions(
      primary: 'Use bank\'s',
      onPrimary: () => useStatementAmount(f),
      onSkip: () => setState(() => done[f] = _Done.kept),
      skipTip: 'Keep Nectar\'s amount',
    ),
  );

  Widget _extraRow(Finding f) {
    final t = f.txn!;
    final signed = t.accountId == widget.account.id && t.type.isOutflow
        ? -t.amount
        : t.amount;
    return _row(
      date: t.date,
      title: t.description,
      tags: [
        Chip2.info(t.type.label),
        if (t.category != null) Chip2.quiet(t.category!),
      ],
      amount: signed,
      state: done[f],
      actions: _Actions(
        primary: 'Keep',
        onPrimary: () => setState(() => done[f] = _Done.kept),
        danger: 'Delete',
        onDanger: () => delete(f),
      ),
    );
  }

  Widget _splitRow(Finding f) => _row(
    date: f.lines.first.date,
    title: f.txn!.description,
    tags: [for (final l in f.lines) Chip2.quiet(moneyExact(l.amount.abs()))],
    bankText: f.lines.map((l) => cleanNarration(l.narration)).join(' + '),
    amount: f.lines.fold(0, (a, l) => a + l.amount),
    actions: Icon(Icons.check, color: NColors.accent, size: 18),
  );
}

/// The same buttons in the same places on every row: a main action, then
/// small icon buttons.
class _Actions extends StatelessWidget {
  const _Actions({
    required this.primary,
    required this.onPrimary,
    this.onEdit,
    this.onSkip,
    this.editTip = 'Change before adding',
    this.skipTip = 'Skip',
    this.danger,
    this.onDanger,
  });
  final String primary;
  final VoidCallback onPrimary;
  final VoidCallback? onEdit;
  final VoidCallback? onSkip;
  final String editTip;
  final String skipTip;
  final String? danger;
  final VoidCallback? onDanger;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (onSkip != null)
        IconButton(
          tooltip: skipTip,
          visualDensity: VisualDensity.compact,
          icon: Icon(Icons.close, size: 18, color: NColors.muted),
          onPressed: onSkip,
        ),
      if (onEdit != null)
        IconButton(
          tooltip: editTip,
          visualDensity: VisualDensity.compact,
          icon: Icon(Icons.edit_outlined, size: 18, color: NColors.muted),
          onPressed: onEdit,
        ),
      if (danger != null)
        TextButton(
          style: TextButton.styleFrom(foregroundColor: NColors.danger),
          onPressed: onDanger,
          child: Text(danger!),
        ),
      const SizedBox(width: 4),
      SizedBox(
        width: 104,
        child: FilledButton.tonal(
          style: FilledButton.styleFrom(
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 8),
          ),
          onPressed: onPrimary,
          child: Text(primary, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      ),
    ],
  );
}

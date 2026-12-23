// Settings → Google Sheets, and the list of changes from your sheets.
import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nectar_core/nectar_core.dart';

import '../platform/google_sheets.dart';
import '../state/app_state.dart';
import '../state/sheets_sync.dart';
import 'format.dart';
import 'theme.dart';
import 'widgets.dart';

String _ago(DateTime t) {
  final d = DateTime.now().difference(t);
  if (d.inMinutes < 1) return 'just now';
  if (d.inMinutes < 60) return '${d.inMinutes} min ago';
  if (d.inHours < 24) return '${d.inHours} h ago';
  return fullDate(t.toLocal());
}

class SheetsPanel extends StatelessWidget {
  const SheetsPanel({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: state.sheets,
    builder: (context, _) => _build(context),
  );

  Widget _build(BuildContext context) {
    final g = state.sheets;
    if (!g.supported) {
      return Panel(
        padding: EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionTitle('Google Sheets'),
            Text(
              'Your Mac keeps your two Google Sheets in step with Nectar. '
              'Changes made here reach the sheets through your Mac.',
              style: TextStyle(fontSize: 13, color: NColors.muted),
            ),
          ],
        ),
      );
    }
    Widget step(int n, String title, Widget body, {bool done = false}) =>
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                width: 24,
                height: 24,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: done ? NColors.accent : NColors.field,
                ),
                child: done
                    ? Icon(Icons.check, size: 15, color: NColors.onAccent)
                    : Text(
                        '$n',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 4),
                    body,
                  ],
                ),
              ),
            ],
          ),
        );

    final email = g.email;
    return Panel(
      key: const Key('sheetsPanel'),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionTitle('Google Sheets'),
          Text(
            'Keeps your Personal Finance sheet and Business tracker in step '
            'with Nectar, both ways. Changes typed in a sheet wait here for '
            'you to approve.',
            style: TextStyle(fontSize: 13, color: NColors.muted),
          ),
          const SizedBox(height: 14),
          step(
            1,
            'Add your Google key',
            email == null
                ? Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton.icon(
                      key: const Key('sheetsKey'),
                      onPressed: () => _pickKey(context),
                      icon: const Icon(Icons.key, size: 16),
                      label: const Text('Choose key file (.json)'),
                    ),
                  )
                : Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    children: [
                      Text(
                        'Share both sheets, as Editor, with:',
                        style: TextStyle(fontSize: 13, color: NColors.muted),
                      ),
                      SelectableText(
                        email,
                        style: const TextStyle(fontWeight: FontWeight.w500),
                      ),
                      IconButton(
                        tooltip: 'Copy',
                        icon: const Icon(Icons.copy, size: 16),
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: email));
                          showMessage(context, 'Email copied');
                        },
                      ),
                      TextButton(
                        onPressed: () => _pickKey(context),
                        child: const Text('Change key'),
                      ),
                    ],
                  ),
            done: email != null,
          ),
          step(
            2,
            'Link your sheets',
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final b in SheetBook.values)
                  _LinkRow(state: state, which: b, enabled: email != null),
              ],
            ),
            done: g.ready,
          ),
          step(
            3,
            'Sync',
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    FilledButton.icon(
                      key: const Key('sheetsSyncNow'),
                      onPressed: !g.ready || g.running ? null : g.syncNow,
                      icon: g.running
                          ? SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: NColors.onAccent,
                              ),
                            )
                          : const Icon(Icons.sync, size: 16),
                      label: Text(g.running ? 'Syncing…' : 'Sync now'),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        g.error ??
                            (g.lastRun == null
                                ? 'Not synced yet'
                                : '${_ago(g.lastRun!)} · ${g.lastResult ?? ''}'),
                        style: TextStyle(
                          fontSize: 12,
                          color: g.error != null
                              ? NColors.danger
                              : NColors.muted,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Switch(
                      key: const Key('sheetsAuto'),
                      value: g.auto,
                      onChanged: g.setAuto,
                    ),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Every 5 minutes while Nectar is open',
                        style: TextStyle(fontSize: 13),
                      ),
                    ),
                  ],
                ),
                if (g.id(SheetBook.personal) != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      g.billLinksProblem == null
                          ? 'The Log tab\'s Bill column links to each '
                                'entry\'s bill in Google Drive '
                                '(${g.billLinks.length} linked so far).'
                          : 'Bill column: the bill names show for now. To '
                                'make them links: ${g.billLinksProblem} '
                                '(Steps: console.cloud.google.com → your '
                                'key\'s project → APIs → enable "Google Drive '
                                'API"; then in Drive, share the "Nectar" '
                                'folder with ${g.email ?? 'the key\'s email'} '
                                'as Viewer.)',
                      key: const Key('billLinksNote'),
                      style: TextStyle(
                        fontSize: 12,
                        color: g.billLinksProblem == null
                            ? NColors.muted
                            : NColors.warn,
                      ),
                    ),
                  ),
                if (g.incoming.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: FilledButton.tonalIcon(
                        key: const Key('sheetsReview'),
                        onPressed: () => showSheetChanges(context, state),
                        icon: const Icon(Icons.inbox_outlined, size: 16),
                        label: Text(
                          'Review ${g.incoming.length} '
                          '${g.incoming.length == 1 ? 'change' : 'changes'} '
                          'from your sheets',
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            done: g.lastRun != null && g.error == null,
          ),
        ],
      ),
    );
  }

  Future<void> _pickKey(BuildContext context) async {
    final f = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(
          label: 'Google key',
          extensions: ['json'],
          uniformTypeIdentifiers: ['public.json'],
        ),
      ],
    );
    if (f == null) return;
    final mail = await state.sheets.setKey(await f.readAsString());
    if (!context.mounted) return;
    showMessage(
      context,
      mail == null
          ? 'That isn\'t a service account key. Download a JSON key for the '
                'service account in Google Cloud.'
          : 'Key added for $mail',
    );
  }
}

class _LinkRow extends StatefulWidget {
  const _LinkRow({
    required this.state,
    required this.which,
    required this.enabled,
  });
  final AppState state;
  final SheetBook which;
  final bool enabled;

  @override
  State<_LinkRow> createState() => _LinkRowState();
}

class _LinkRowState extends State<_LinkRow> {
  final c = TextEditingController();
  bool busy = false;
  String? error;

  String get label => widget.which == SheetBook.personal
      ? 'Personal Finance sheet'
      : 'Business tracker';

  Future<void> link() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.state.sheets.link(widget.which, c.text);
      c.clear();
    } on SheetsError catch (e) {
      error = e.message;
    } catch (e) {
      error = '$e';
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final g = widget.state.sheets;
    final linked = g.id(widget.which);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: linked != null
          ? Row(
              children: [
                Icon(Icons.check_circle, size: 16, color: NColors.accent),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '$label: ${g.title(widget.which)?.isNotEmpty ?? false ? g.title(widget.which) : 'linked'}',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                TextButton(
                  onPressed: () => g.unlink(widget.which),
                  child: const Text('Unlink'),
                ),
              ],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextField(
                    key: Key('sheetsLink-${widget.which.name}'),
                    controller: c,
                    enabled: widget.enabled && !busy,
                    decoration: InputDecoration(
                      labelText: '$label link',
                      hintText: 'https://docs.google.com/spreadsheets/d/…',
                      errorText: error,
                      errorMaxLines: 3,
                      isDense: true,
                    ),
                    onSubmitted: (_) => link(),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  key: Key('sheetsLinkGo-${widget.which.name}'),
                  onPressed: !widget.enabled || busy ? null : link,
                  child: Text(busy ? 'Checking…' : 'Link'),
                ),
              ],
            ),
    );
  }
}

// ------------------------------------------------------------ review

Future<void> showSheetChanges(BuildContext context, AppState s) =>
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => _ChangesPage(state: s)));

class _ChangesPage extends StatelessWidget {
  const _ChangesPage({required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: state.sheets,
    builder: (context, _) {
      final g = state.sheets;
      final list = g.incoming;
      final clean = list
          .where(
            (i) =>
                i.change.kind == ChangeKind.removed ||
                (i.change.parsed?.ok ?? false),
          )
          .length;
      return Scaffold(
        appBar: AppBar(
          title: const Text('From your sheets'),
          actions: [
            if (clean > 1)
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: FilledButton.tonal(
                  key: const Key('approveAll'),
                  onPressed: g.approveAllClean,
                  child: Text('Take all $clean'),
                ),
              ),
          ],
        ),
        body: list.isEmpty
            ? const Center(child: EmptyNote('Nothing waiting. All in step.'))
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  for (final i in list)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _ChangeCard(state: state, item: i),
                    ),
                ],
              ),
      );
    },
  );
}

class _ChangeCard extends StatelessWidget {
  const _ChangeCard({required this.state, required this.item});
  final AppState state;
  final Incoming item;

  @override
  Widget build(BuildContext context) {
    final g = state.sheets;
    final c = item.change;
    final where =
        '${item.book == SheetBook.personal ? 'Personal' : 'Tracker'} · ${c.tab}'
        '${c.row == null ? '' : ' row ${c.row! + 1}'}';
    final (String badge, Color color) = switch (c.kind) {
      ChangeKind.added => ('New in the sheet', NColors.biz),
      ChangeKind.changed => ('Changed in the sheet', NColors.warn),
      ChangeKind.removed => ('Deleted from the sheet', NColors.danger),
      ChangeKind.both => ('Changed in both', NColors.danger),
    };
    final issues = c.kind == ChangeKind.removed
        ? const <String>[]
        : (c.parsed?.issues ?? const []);
    final diffs = c.kind == ChangeKind.added || c.kind == ChangeKind.removed
        ? const <String, (String, String)>{}
        : c.differences;
    return Panel(
      key: Key('change-${c.key}'),
      padding: const EdgeInsets.fromLTRB(14, 12, 12, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Chip2(badge, fg: color, bg: color.withValues(alpha: 0.1)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  where,
                  style: TextStyle(fontSize: 12, color: NColors.muted),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(c.title, style: const TextStyle(fontWeight: FontWeight.w600)),
          for (final e in diffs.entries)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: '${e.key}: ',
                      style: TextStyle(color: NColors.muted),
                    ),
                    TextSpan(
                      text: e.value.$1.isEmpty ? '(empty)' : e.value.$1,
                      style: TextStyle(
                        decoration: TextDecoration.lineThrough,
                        color: NColors.muted,
                      ),
                    ),
                    const TextSpan(text: '  →  '),
                    TextSpan(
                      text: e.value.$2.isEmpty ? '(empty)' : e.value.$2,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
                style: const TextStyle(fontSize: 13),
              ),
            ),
          for (final m in issues)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(
                children: [
                  Icon(Icons.error_outline, size: 15, color: NColors.danger),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      m,
                      style: TextStyle(fontSize: 13, color: NColors.danger),
                    ),
                  ),
                ],
              ),
            ),
          if (issues.isNotEmpty)
            Padding(
              padding: EdgeInsets.only(top: 4),
              child: Text(
                'Fix it in the sheet and sync again, or leave it out.',
                style: TextStyle(fontSize: 12, color: NColors.muted),
              ),
            ),
          const SizedBox(height: 6),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            runSpacing: 6,
            children: [
              if (c.kind == ChangeKind.added)
                TextButton(
                  key: Key('ignore-${c.key}'),
                  onPressed: () => g.ignore(item),
                  child: const Text('Leave out'),
                )
              else
                TextButton(
                  key: Key('keep-${c.key}'),
                  onPressed: () => g.keepNectar(item),
                  child: Text(
                    c.kind == ChangeKind.removed
                        ? 'Put it back in the sheet'
                        : 'Keep Nectar\'s',
                  ),
                ),
              if (issues.isEmpty)
                FilledButton.tonal(
                  key: Key('approve-${c.key}'),
                  onPressed: () => g.approve(item),
                  child: Text(switch (c.kind) {
                    ChangeKind.added => 'Add to Nectar',
                    ChangeKind.removed => 'Delete in Nectar',
                    _ => 'Use the sheet\'s',
                  }),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

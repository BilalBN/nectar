import 'package:material_ui/material_ui.dart';
import 'package:nectar_core/nectar_core.dart';

import '../platform/share_in.dart';
import '../platform/statement_file.dart';
import '../state/app_state.dart';
import 'entry_editor.dart';
import 'pages/statement_page.dart';
import 'widgets.dart';

/// Opens whatever was shared into Nectar:
/// - text (a bank SMS) becomes a new entry, read like quick add;
/// - a PDF that reads as a statement opens the statement check;
/// - photos and other PDFs become a new entry with them attached.
Future<void> openShared(
  BuildContext context,
  AppState state,
  SharedBatch batch,
) async {
  if (batch.files.isEmpty) {
    final text = batch.text!.trim();
    await _newEntry(context, state, state.quick.parse(text), text, const []);
    return;
  }
  if (batch.files.length == 1 && batch.files.single.isPdf) {
    final f = batch.files.single;
    final kind = await _statementOrBill(f);
    if (!context.mounted) return;
    var asStatement = kind.$1 == _Kind.statement;
    if (kind.$1 == _Kind.locked) {
      // Can't look inside without the password: ask what it is.
      final pick = await _ask(context, f.name);
      if (pick == null || !context.mounted) return;
      asStatement = pick == _Kind.statement;
    }
    if (asStatement) {
      await checkStatementFile(
        context,
        state,
        null,
        f.name,
        f.bytes,
        opened: kind.$2,
      );
      return;
    }
  }
  final text = batch.text?.trim() ?? '';
  final draft = text.isEmpty
      ? Draft(text: '', date: state.today)
      : state.quick.parse(text);
  await _newEntry(context, state, draft, text, batch.files);
}

enum _Kind { statement, bill, locked }

/// A PDF with a table of dated money rows (3 or more) is a statement.
Future<(_Kind, StatementSource?)> _statementOrBill(SharedFile f) async {
  try {
    var locked = false;
    final src = await openStatement(
      f.name,
      f.bytes,
      askPassword: (_) async {
        locked = true;
        return null;
      },
    );
    if (locked) return (_Kind.locked, null);
    final st = readStatement(src, const {});
    return st.lines.length >= 3 ? (_Kind.statement, src) : (_Kind.bill, null);
  } on WrongPassword {
    return (_Kind.locked, null);
  } catch (_) {
    return (_Kind.bill, null);
  }
}

Future<_Kind?> _ask(BuildContext context, String name) => showDialog<_Kind>(
  context: context,
  builder: (ctx) => SimpleDialog(
    key: const Key('sharedWhat'),
    title: Text('What is $name?'),
    children: [
      SimpleDialogOption(
        key: const Key('sharedStatement'),
        onPressed: () => Navigator.of(ctx).pop(_Kind.statement),
        child: const ListTile(
          leading: Icon(Icons.receipt_long_outlined),
          title: Text('A bank or card statement'),
          subtitle: Text('Check it against your entries'),
        ),
      ),
      SimpleDialogOption(
        key: const Key('sharedBill'),
        onPressed: () => Navigator.of(ctx).pop(_Kind.bill),
        child: const ListTile(
          leading: Icon(Icons.description_outlined),
          title: Text('A bill'),
          subtitle: Text('Attach it to a new entry'),
        ),
      ),
    ],
  ),
);

Future<void> _newEntry(
  BuildContext context,
  AppState state,
  Draft draft,
  String heard,
  List<SharedFile> files,
) async {
  // The bills go on the entry before it opens, so you see them there. If
  // you close it without saving, they go too.
  draft.id ??= newId();
  for (final f in files) {
    await state.files.add('txn:${draft.id}', f.name, f.bytes);
  }
  if (!context.mounted) return;
  final saved = await EntryEditor.show(
    context,
    state: state,
    draft: draft,
    heard: heard.isEmpty ? null : heard,
    onSave: state.saveDraft,
    attachNew: true,
  );
  if (saved == true && context.mounted) showMessage(context, 'Saved');
}

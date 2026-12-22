import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../state/app_state.dart';
import 'pages/statement_page.dart';
import 'theme.dart';

/// The statements saved from Gmail into your Drive folder that you haven't
/// looked at: open one to check it, or put it aside.
Future<void> showNewStatements(BuildContext context, AppState state) =>
    showDialog<void>(
      context: context,
      builder: (ctx) => ListenableBuilder(
        listenable: state,
        builder: (ctx, _) {
          final files = state.newStatements;
          return AlertDialog(
            key: const Key('statementsInbox'),
            title: const Text('New statements from Gmail'),
            content: SizedBox(
              width: 480,
              child: files.isEmpty
                  ? const Text('All looked at.')
                  : ListView(
                      shrinkWrap: true,
                      children: [
                        for (final f in files) _row(context, ctx, state, f),
                      ],
                    ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Close'),
              ),
            ],
          );
        },
      ),
    );

/// [page] opens the statement once the list ([dialog]) closes.
Widget _row(BuildContext page, BuildContext dialog, AppState state, File f) {
  final name = f.uri.pathSegments.last;
  return ListTile(
    key: Key('newStatement-$name'),
    contentPadding: EdgeInsets.zero,
    leading: Icon(Icons.receipt_long_outlined, color: NColors.accent),
    title: Text(name, maxLines: 2, overflow: TextOverflow.ellipsis),
    trailing: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextButton(
          key: Key('skipStatement-$name'),
          onPressed: () => state.statementSeen(f),
          child: const Text('Not needed'),
        ),
        FilledButton.tonal(
          key: Key('openStatement-$name'),
          onPressed: () async {
            final bytes = await f.readAsBytes();
            if (!dialog.mounted) return;
            Navigator.of(dialog).pop();
            await state.statementSeen(f);
            if (!page.mounted) return;
            await checkStatementFile(page, state, null, name, bytes);
          },
          child: const Text('Check'),
        ),
      ],
    ),
  );
}

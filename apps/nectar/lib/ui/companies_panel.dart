import 'package:material_ui/material_ui.dart';
import 'package:nectar_core/nectar_core.dart';

import '../state/app_state.dart';
import 'editors.dart';
import 'form_sheet.dart';
import 'format.dart';
import 'theme.dart';
import 'widgets.dart';

/// Companies on entries: which sit together (Gridnova under C4B) and the
/// "from this date, C4B becomes Gridnova" switch.
class CompaniesPanel extends StatelessWidget {
  const CompaniesPanel({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final b = state.book!;
    final c = b.companies;
    final companies = [
      for (final e in b.entities)
        if (normalizeName(e) != 'personal') e,
    ];
    return Panel(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionTitle(
            'Companies',
            trailing: TextButton.icon(
              onPressed: () async {
                final n = await askText(
                  context,
                  title: 'Add a company',
                  label: 'Name',
                  action: 'Add',
                );
                if (n != null) await state.addCompany(n);
              },
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Add'),
            ),
          ),
          for (final e in companies)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 8),
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: NColors.rule)),
              ),
              child: Row(
                children: [
                  Chip2.entity(e),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _status(c, e),
                      style: const TextStyle(
                        fontSize: 12,
                        color: NColors.muted,
                      ),
                    ),
                  ),
                  DropdownButton<String?>(
                    value: c.groups[e],
                    hint: const Text('On its own'),
                    underline: const SizedBox.shrink(),
                    items: [
                      const DropdownMenuItem(
                        value: null,
                        child: Text('On its own'),
                      ),
                      for (final x in companies)
                        if (x != e)
                          DropdownMenuItem(value: x, child: Text('Under $x')),
                    ],
                    onChanged: (v) => state.setCompanyGroup(e, v),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 8),
          for (final r in c.renames)
            Panel(
              color: NColors.infoTint,
              borderColor: NColors.infoTint,
              padding: const EdgeInsets.all(10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'From ${fullDate(r.fromDate)}, new entries use ${r.to} instead of ${r.from}. '
                      'Entries before that keep ${r.from}.',
                    ),
                  ),
                  TextButton(
                    onPressed: () => state.undoReplaceCompany(r.from),
                    child: const Text('Undo'),
                  ),
                ],
              ),
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              key: const Key('replaceCompany'),
              onPressed: () => _replace(context, companies),
              child: const Text('Replace a company from a date…'),
            ),
          ),
        ],
      ),
    );
  }

  String _status(Companies c, String e) {
    final r = c.renames.where((r) => normalizeName(r.from) == normalizeName(e));
    if (r.isNotEmpty) {
      return 'Replaced by ${r.first.to} from ${fullDate(r.first.fromDate)}';
    }
    final g = c.groups[e];
    return g == null ? 'Totals on its own' : 'Totals shown under $g';
  }

  Future<void> _replace(BuildContext context, List<String> companies) async {
    if (companies.length < 2) {
      showMessage(context, 'Add the new company first.');
      return;
    }
    var from = companies.firstWhere(
      (e) => normalizeName(e) == 'c4b',
      orElse: () => companies.first,
    );
    var to = companies.firstWhere(
      (e) => normalizeName(e) == 'gridnova' && e != from,
      orElse: () => companies.firstWhere((e) => e != from),
    );
    var date = state.today;
    final ok = await showFormSheet<bool>(
      context,
      StatefulBuilder(
        builder: (context, set) => FormSheet(
          title: 'Replace a company',
          subtitle:
              'Nothing already saved changes. From the date you pick, new entries '
              'and quick entry use the new name, and the old one is hidden from '
              'the company list for new entries.',
          fields: [
            LabeledPicker<String>(
              label: 'Old name',
              value: from,
              items: {for (final e in companies) e: e},
              onChanged: (v) => set(() => from = v),
            ),
            LabeledPicker<String>(
              label: 'New name',
              value: to,
              items: {for (final e in companies) e: e},
              onChanged: (v) => set(() => to = v),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('From'),
              subtitle: Text(fullDate(date)),
              trailing: const Icon(Icons.calendar_today_outlined, size: 18),
              onTap: () async {
                final d = await showDatePicker(
                  context: context,
                  initialDate: date,
                  firstDate: state.book!.startDate,
                  lastDate: DateTime(2100),
                );
                if (d != null) set(() => date = dateOnly(d));
              },
            ),
          ],
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: from == to
                  ? null
                  : () => Navigator.of(context).pop(true),
              child: const Text('Replace'),
            ),
          ],
        ),
      ),
    );
    if (ok == true) await state.replaceCompany(from, to, date);
  }
}

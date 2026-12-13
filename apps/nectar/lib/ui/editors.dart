import 'package:material_ui/material_ui.dart';
import 'package:nectar_core/nectar_core.dart';

import '../state/app_state.dart';
import 'form_sheet.dart';
import 'format.dart';
import 'theme.dart';

String _rupees(Paise p) {
  final r = p / 100;
  return r == r.roundToDouble() ? r.round().toString() : r.toStringAsFixed(2);
}

Paise? _paise(String text) {
  final t = text.replaceAll(',', '').trim();
  if (t.isEmpty) return 0;
  final v = evaluateArithmetic(t);
  return v == null ? null : rupeesToPaise(v);
}

// ------------------------------------------------------------- accounts

/// Add or edit a bank account, card, wallet or cash. Returns true if saved.
Future<bool?> showAccountEditor(
  BuildContext context,
  AppState state, {
  Account? account,
  AccountKind kind = AccountKind.bank,
}) => showFormSheet<bool>(
  context,
  _AccountEditor(state: state, account: account, kind: kind),
);

class _AccountEditor extends StatefulWidget {
  const _AccountEditor({required this.state, this.account, required this.kind});
  final AppState state;
  final Account? account;
  final AccountKind kind;

  @override
  State<_AccountEditor> createState() => _AccountEditorState();
}

class _AccountEditorState extends State<_AccountEditor> {
  late final a = widget.account;
  late AccountKind kind = a?.kind ?? widget.kind;
  late Ownership owner = a?.ownership ?? Ownership.own;
  late final name = TextEditingController(text: a?.name ?? '');
  late final aliases = TextEditingController(text: a?.aliases.join(', ') ?? '');
  late final holder = TextEditingController(text: a?.holder ?? '');
  late final last4 = TextEditingController(text: a?.last4 ?? '');
  late final opening = TextEditingController(
    text: a == null ? '' : _rupees(a!.openingBalance),
  );
  late final limit = TextEditingController(
    text: a?.cardLimit == null ? '' : _rupees(a!.cardLimit!),
  );
  late final stmtDay = TextEditingController(
    text: a?.statementDay?.toString() ?? '',
  );
  late final dueDay = TextEditingController(text: a?.dueDay?.toString() ?? '');
  String? error;

  bool get isCard => kind == AccountKind.creditCard;

  Future<void> save() async {
    final n = name.text.trim();
    final s = widget.state;
    if (n.isEmpty) return setState(() => error = 'Give it a name.');
    final clash = s.book!.accounts.any(
      (x) => x.id != a?.id && normalizeName(x.name) == normalizeName(n),
    );
    if (clash) return setState(() => error = 'There is already a "$n".');
    final open = _paise(opening.text);
    final lim = limit.text.trim().isEmpty ? null : _paise(limit.text);
    int? day(TextEditingController c) {
      final v = int.tryParse(c.text.trim());
      return v == null || v < 1 || v > 31 ? null : v;
    }

    if (open == null) {
      return setState(() => error = 'Check the opening amount.');
    }
    final al = [
      for (final x in aliases.text.split(','))
        if (x.trim().isNotEmpty) x.trim(),
    ];
    final draft = Account(
      id: a?.id ?? '',
      name: n,
      kind: kind,
      aliases: al,
      ownership: owner,
      holder: holder.text.trim().isEmpty ? null : holder.text.trim(),
      last4: last4.text.trim().isEmpty ? null : last4.text.trim(),
      openingBalance: open,
      cardLimit: isCard ? lim : null,
      statementDay: isCard ? day(stmtDay) : null,
      dueDay: isCard ? day(dueDay) : null,
      archived: a?.archived ?? false,
    );
    if (a == null) {
      await s.addAccount(draft);
    } else {
      await s.saveAccount(draft);
    }
    if (mounted) Navigator.of(context).pop(true);
  }

  Future<void> archive() async {
    await widget.state.saveAccount(a!.copyWith(archived: !a!.archived));
    if (mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final start = fullDate(widget.state.book!.startDate);
    return FormSheet(
      onSubmit: save,
      title: a == null ? 'Add account or card' : 'Edit ${a!.name}',
      subtitle: a == null
          ? null
          : 'Past entries stay with this account; only its details change.',
      fields: [
        LabeledField(
          label: 'Name',
          controller: name,
          hint: 'HDFC Bank, IDFC Mayura CC',
          fieldKey: const Key('accName'),
        ),
        LabeledPicker<AccountKind>(
          label: 'Type',
          value: kind,
          items: {for (final k in AccountKind.values) k: k.label},
          onChanged: (v) => setState(() => kind = v),
        ),
        LabeledPicker<Ownership>(
          label: 'Whose money',
          value: owner,
          items: const {
            Ownership.own: 'Mine',
            Ownership.company: 'A company\'s',
            Ownership.thirdParty: 'Someone else\'s (I use it)',
          },
          onChanged: (v) => setState(() => owner = v),
        ),
        if (owner != Ownership.own)
          LabeledField(label: 'Account holder', controller: holder),
        LabeledField(
          label: isCard ? 'Amount owed on $start (₹)' : 'Balance on $start (₹)',
          controller: opening,
          number: true,
          help: 'Nectar adds your entries from this date to this amount.',
          fieldKey: const Key('accOpening'),
        ),
        LabeledField(
          label: 'Other names (optional)',
          controller: aliases,
          hint: 'hdfc savings, rupay',
          help: 'Separate with commas. Quick entry and statements match these.',
        ),
        LabeledField(label: 'Last 4 digits (optional)', controller: last4),
        if (isCard) ...[
          LabeledField(
            label: 'Card limit (₹)',
            controller: limit,
            number: true,
          ),
          Row(
            children: [
              Expanded(
                child: LabeledField(
                  label: 'Statement day',
                  controller: stmtDay,
                  number: true,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: LabeledField(
                  label: 'Due day',
                  controller: dueDay,
                  number: true,
                ),
              ),
            ],
          ),
        ],
        if (error != null)
          Text(error!, style: const TextStyle(color: NColors.danger)),
      ],
      actions: [
        if (a != null)
          TextButton(
            onPressed: archive,
            child: Text(a!.archived ? 'Bring back' : 'Archive'),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('accSave'),
          onPressed: save,
          child: const Text('Save'),
        ),
      ],
    );
  }
}

// ----------------------------------------------------------------- dues

/// Add or edit a person or company in Dues. Returns true if saved.
Future<bool?> showPartyEditor(
  BuildContext context,
  AppState state, {
  Party? party,
}) => showFormSheet<bool>(context, _PartyEditor(state: state, party: party));

class _PartyEditor extends StatefulWidget {
  const _PartyEditor({required this.state, this.party});
  final AppState state;
  final Party? party;

  @override
  State<_PartyEditor> createState() => _PartyEditorState();
}

class _PartyEditorState extends State<_PartyEditor> {
  late final p = widget.party;
  late PartyKind kind = p?.kind ?? PartyKind.person;
  late String? linked = p?.linkedAccountId;
  late final name = TextEditingController(text: p?.name ?? '');
  late final theyOwe = TextEditingController(
    text: p == null || p!.openingTheyOwe == 0 ? '' : _rupees(p!.openingTheyOwe),
  );
  late final iOwe = TextEditingController(
    text: p == null || p!.openingIOwe == 0 ? '' : _rupees(p!.openingIOwe),
  );
  late final notes = TextEditingController(text: p?.notes ?? '');
  String? error;

  Future<void> save() async {
    final s = widget.state;
    final n = name.text.trim();
    if (n.isEmpty) return setState(() => error = 'Give a name.');
    final clash = s.book!.parties.any(
      (x) => x.id != p?.id && normalizeName(x.name) == normalizeName(n),
    );
    if (clash) return setState(() => error = '"$n" is already in Dues.');
    final a = _paise(theyOwe.text), b = _paise(iOwe.text);
    if (a == null || b == null) {
      return setState(() => error = 'Check the amounts.');
    }
    final saved = Party(
      id: p?.id ?? '',
      name: n,
      kind: kind,
      linkedAccountId: linked,
      openingTheyOwe: a,
      openingIOwe: b,
      notes: notes.text.trim().isEmpty ? null : notes.text.trim(),
      archived: p?.archived ?? false,
    );
    await s.saveParty(saved, isNew: p == null);
    if (mounted) Navigator.of(context).pop(true);
  }

  Future<void> archive() async {
    await widget.state.saveParty(p!.copyWith(archived: !p!.archived));
    if (mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final start = fullDate(s.book!.startDate);
    return FormSheet(
      onSubmit: save,
      title: p == null ? 'Add to Dues' : 'Edit ${p!.name}',
      subtitle: p == null
          ? 'A person or company you lend to, borrow from or claim from.'
          : 'Past entries stay with ${p!.name}; only these details change.',
      fields: [
        LabeledField(
          label: 'Name',
          controller: name,
          fieldKey: const Key('partyName'),
        ),
        LabeledPicker<PartyKind>(
          label: 'Kind',
          value: kind,
          items: {for (final k in PartyKind.values) k: k.label},
          onChanged: (v) => setState(() => kind = v),
        ),
        LabeledField(
          label: 'They owed me on $start (₹)',
          controller: theyOwe,
          number: true,
        ),
        LabeledField(
          label: 'I owed them on $start (₹)',
          controller: iOwe,
          number: true,
        ),
        LabeledPicker<String?>(
          label: 'Linked account (optional)',
          value: linked,
          items: {
            null: 'None',
            for (final a in s.book!.accounts.where((a) => !a.archived))
              a.id: a.name,
          },
          onChanged: (v) => setState(() => linked = v),
        ),
        LabeledField(label: 'Notes (optional)', controller: notes),
        if (error != null)
          Text(error!, style: const TextStyle(color: NColors.danger)),
      ],
      actions: [
        if (p != null)
          TextButton(
            onPressed: archive,
            child: Text(p!.archived ? 'Bring back' : 'Archive'),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('partySave'),
          onPressed: save,
          child: const Text('Save'),
        ),
      ],
    );
  }
}

/// Asks for one line of text, e.g. a new category name.
Future<String?> askText(
  BuildContext context, {
  required String title,
  required String label,
  String initial = '',
  String action = 'Save',
}) {
  final c = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: c,
        autofocus: true,
        decoration: InputDecoration(labelText: label),
        onSubmitted: (v) => Navigator.of(ctx).pop(v),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(c.text),
          child: Text(action),
        ),
      ],
    ),
  );
}

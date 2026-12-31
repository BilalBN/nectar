// Forms for every business record. Each opens as a card on the Mac and
// full screen on a phone, shows what the sheet would calculate as you type,
// and saves only when you press Save.
import 'package:material_ui/material_ui.dart';
import 'package:nectar_core/nectar_core.dart';

import '../../state/app_state.dart';
import '../editors.dart' show askText;
import '../attachments.dart';
import '../form_sheet.dart';
import '../format.dart';
import '../theme.dart';
import 'common.dart';

// ------------------------------------------------------------ shared bits

class DateField extends StatelessWidget {
  const DateField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.optional = false,
  });
  final String label;
  final DateTime? value;
  final ValueChanged<DateTime?> onChanged;
  final bool optional;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: InkWell(
      onTap: () async {
        final picked = await showDatePicker(
          context: context,
          initialDate: value ?? DateTime.now(),
          firstDate: DateTime(2020),
          lastDate: DateTime(2100),
        );
        if (picked != null) onChanged(dateOnly(picked));
      },
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
          suffixIcon: optional && value != null
              ? IconButton(
                  tooltip: 'Clear',
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: () => onChanged(null),
                )
              : const Icon(Icons.calendar_today_outlined, size: 18),
        ),
        child: Text(value == null ? 'Not set' : dayDate(value!)),
      ),
    ),
  );
}

/// The calculated figures under a form, so you see what Save will record.
class Preview extends StatelessWidget {
  const Preview(this.rows, {super.key});
  final List<(String, String)> rows;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
    decoration: BoxDecoration(
      color: NColors.field,
      borderRadius: BorderRadius.circular(8),
    ),
    child: Column(
      children: [
        for (final (k, v) in rows)
          KeyValue(k, Text(v), strong: identical(rows.last.$1, k)),
      ],
    ),
  );
}

Widget _error(String? e) => e == null
    ? const SizedBox.shrink()
    : Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(e, style: TextStyle(color: NColors.danger)),
      );

List<Widget> _actions(
  BuildContext context, {
  required VoidCallback onSave,
  VoidCallback? onDelete,
}) => [
  if (onDelete != null)
    TextButton(
      onPressed: onDelete,
      style: TextButton.styleFrom(foregroundColor: NColors.danger),
      child: const Text('Delete'),
    ),
  TextButton(
    onPressed: () => Navigator.of(context).pop(),
    child: const Text('Cancel'),
  ),
  FilledButton(
    key: const Key('bizSave'),
    onPressed: onSave,
    child: const Text('Save'),
  ),
];

Future<bool> _confirm(BuildContext context, String text) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        content: Text(text),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    ) ??
    false;

String _r(Paise? p) => p == null ? '' : amountInput(p);

Map<String?, String> _projects(BusinessBook b) => {
  for (final p in b.projects) p.id: '${p.code} · ${p.name}',
};

Map<String?, String> _accounts(BusinessBook b) => {
  for (final a in b.accounts) a.id: a.name,
};

/// Says where money through your own account is kept: once, in your
/// ledger, tagged as business.
class LedgerNote extends StatelessWidget {
  const LedgerNote({super.key, required this.state, required this.accountIds});
  final AppState state;
  final List<String?> accountIds;

  @override
  Widget build(BuildContext context) {
    final names = [
      for (final id in accountIds)
        if (ledgerIdOf(id ?? '') case final l?)
          state.book!.account(l)?.name ?? l,
    ];
    if (names.isEmpty) {
      return Padding(
        padding: EdgeInsets.only(bottom: 8),
        child: Text(
          'Kept on the business side only (not one of your accounts).',
          style: TextStyle(color: NColors.muted, fontSize: 12),
        ),
      );
    }
    return Padding(
      key: const Key('ledgerNote'),
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Icon(Icons.link, size: 16, color: NColors.muted),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              'Saved once, in your ledger (${names.join(', ')}), '
              'tagged as business.',
              style: TextStyle(color: NColors.muted, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}

/// Deleting money: for an entry in your ledger, either make it personal
/// again or delete it everywhere. Null if cancelled.
Future<bool?> _confirmMoneyDelete(
  BuildContext context,
  String id,
  String what,
) async {
  if (txnIdOf(id) == null) {
    return await _confirm(context, 'Delete this $what?') ? true : null;
  }
  return showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text('Remove this $what?'),
      content: const Text(
        'It is an entry in your ledger. Keep it there as a personal entry, '
        'or delete it everywhere?',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c),
          child: const Text('Cancel'),
        ),
        TextButton(
          key: const Key('untagOnly'),
          onPressed: () => Navigator.pop(c, false),
          child: const Text('Keep in ledger'),
        ),
        FilledButton(
          key: const Key('deleteEverywhere'),
          style: FilledButton.styleFrom(backgroundColor: NColors.danger),
          onPressed: () => Navigator.pop(c, true),
          child: const Text('Delete everywhere'),
        ),
      ],
    ),
  );
}

// ---------------------------------------------------------------- project

Future<void> showProjectEditor(
  BuildContext context,
  AppState state, {
  Project? project,
}) => showFormSheet(context, _ProjectEditor(state, project));

class _ProjectEditor extends StatefulWidget {
  const _ProjectEditor(this.state, this.p);
  final AppState state;
  final Project? p;
  @override
  State<_ProjectEditor> createState() => _ProjectEditorState();
}

class _ProjectEditorState extends State<_ProjectEditor> {
  late final p = widget.p;
  late final code = TextEditingController(text: p?.code ?? _nextCode());
  late final name = TextEditingController(text: p?.name ?? '');
  late final client = TextEditingController(text: p?.client ?? '');
  late final gst = TextEditingController(
    text: pctInput(p?.clientGstPct ?? 0.18),
  );
  late final tds = TextEditingController(text: pctInput(p?.tdsPct ?? 0.1));
  late final flow = TextEditingController(text: p?.paymentFlow ?? '');
  late FeeKind feeKind = p?.fee.kind ?? FeeKind.none;
  late final feeValue = TextEditingController(
    text: switch (p?.fee.kind) {
      FeeKind.fixed => _r(p!.fee.amount),
      FeeKind.percent => pctInput(p!.fee.pct),
      _ => '',
    },
  );
  late String? company = p?.company;
  late ProjectStatus status = p?.status ?? ProjectStatus.lead;
  late DateTime? start = p?.start ?? widget.state.today;
  late DateTime? end = p?.end;
  String? error;

  String _nextCode() {
    final n = widget.state.bizBook.projects.length + 1;
    return 'PRJ-${n.toString().padLeft(3, '0')}';
  }

  Future<void> save() async {
    final s = widget.state;
    final c = code.text.trim();
    if (c.isEmpty || name.text.trim().isEmpty) {
      return setState(() => error = 'A project needs an ID and a name.');
    }
    final clash = s.bizBook.projects.any(
      (x) => x.id != p?.id && normalizeName(x.code) == normalizeName(c),
    );
    if (clash) return setState(() => error = '$c is already used.');
    final g = readPct(gst.text) ?? 0;
    final t = readPct(tds.text) ?? 0;
    final next = Project(
      id: p?.id ?? slugId('proj', c),
      code: c,
      name: name.text.trim(),
      company: company,
      client: client.text.trim().isEmpty ? null : client.text.trim(),
      status: status,
      start: start,
      end: end,
      clientGstPct: g,
      tdsPct: t,
      paymentFlow: flow.text.trim().isEmpty ? null : flow.text.trim(),
      fee: s.bizBook.partnerFor(company) == null
          ? (p?.fee ?? const PartnerFee.none())
          : switch (feeKind) {
              FeeKind.none => const PartnerFee.none(),
              FeeKind.fixed => PartnerFee.fixed(readMoney(feeValue.text) ?? 0),
              FeeKind.percent => PartnerFee.percent(
                readPct(feeValue.text) ?? 0,
              ),
            },
    );
    await s.saveBiz(next);
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> delete() async {
    final s = widget.state;
    final b = s.bizBook;
    final id = p!.id;
    final used =
        b.lines.any((l) => l.projectId == id) ||
        b.receipts.any((r) => r.projectId == id) ||
        b.payments.any((r) => r.projectId == id) ||
        b.expenses.any((r) => r.projectId == id);
    if (used) {
      return setState(
        () => error =
            'It has cost lines or payments. Delete those first, or set the '
            'status to Cancelled.',
      );
    }
    if (!await _confirm(context, 'Delete ${p!.code}?')) return;
    await s.deleteBiz(p!);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final companies = {
      ...widget.state.bizCompanies,
      ...widget.state.book!.entities.where((e) => e != 'CAX'),
      ?company,
    };
    return FormSheet(
      onSubmit: save,
      title: p == null ? 'New project' : 'Edit ${p!.code}',
      fields: [
        _error(error),
        LabeledField(label: 'Project ID', controller: code, hint: 'IBM-007'),
        LabeledField(
          label: 'Project name',
          controller: name,
          fieldKey: const Key('projName'),
        ),
        LabeledPicker<String?>(
          label: 'Done by (your company that delivers it)',
          value: company,
          items: {null: 'Not set', for (final c in companies) c: c},
          onChanged: (v) => setState(() => company = v),
        ),
        LabeledField(label: 'Client (who pays)', controller: client),
        LabeledPicker<ProjectStatus>(
          label: 'Status',
          value: status,
          items: {for (final v in ProjectStatus.values) v: v.label},
          onChanged: (v) => setState(() => status = v),
        ),
        DateField(
          label: 'Start',
          value: start,
          optional: true,
          onChanged: (v) => setState(() => start = v),
        ),
        DateField(
          label: 'End',
          value: end,
          optional: true,
          onChanged: (v) => setState(() => end = v),
        ),
        Row(
          children: [
            Expanded(
              child: LabeledField(
                label: 'Client GST %',
                controller: gst,
                number: true,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: LabeledField(
                label: 'TDS the client cuts %',
                controller: tds,
                number: true,
              ),
            ),
          ],
        ),
        if (widget.state.bizBook.partnerFor(company) != null)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: LabeledPicker<FeeKind>(
                  key: const Key('feeKind'),
                  label: '$company\'s fee',
                  value: feeKind,
                  items: const {
                    FeeKind.none: 'No fee',
                    FeeKind.fixed: 'Fixed amount',
                    FeeKind.percent: '% of the price',
                  },
                  onChanged: (v) => setState(() => feeKind = v),
                ),
              ),
              if (feeKind != FeeKind.none) ...[
                const SizedBox(width: 12),
                Expanded(
                  child: LabeledField(
                    fieldKey: const Key('feeValue'),
                    label: feeKind == FeeKind.fixed ? 'Amount (Rs)' : 'Percent',
                    controller: feeValue,
                    number: true,
                  ),
                ),
              ],
            ],
          ),
        LabeledField(
          label: 'How payment flows (notes)',
          controller: flow,
          hint: 'Client pays Antcep, then moved to vendors',
        ),
      ],
      actions: _actions(
        context,
        onSave: save,
        onDelete: p == null ? null : delete,
      ),
    );
  }
}

// ----------------------------------------------------------------- vendor

Future<Vendor?> showVendorEditor(
  BuildContext context,
  AppState state, {
  Vendor? vendor,
  String? name,
}) => showFormSheet<Vendor>(context, _VendorEditor(state, vendor, name));

class _VendorEditor extends StatefulWidget {
  const _VendorEditor(this.state, this.v, this.name);
  final AppState state;
  final Vendor? v;
  final String? name;
  @override
  State<_VendorEditor> createState() => _VendorEditorState();
}

class _VendorEditorState extends State<_VendorEditor> {
  late final v = widget.v;
  late final name = TextEditingController(text: v?.name ?? widget.name ?? '');
  late final services = TextEditingController(text: v?.services ?? '');
  late final contact = TextEditingController(text: v?.contact ?? '');
  late final pay = TextEditingController(text: v?.paymentDetails ?? '');
  late final notes = TextEditingController(text: v?.notes ?? '');
  late final tds = TextEditingController(text: pctInput(v?.defaultTdsPct ?? 0));
  late String? type = v?.type ?? 'Freelancer';
  late String? section = v?.tdsSection;
  String? error;

  static const sections = [
    '194C - Contractor',
    '194J - Professional',
    '194H - Commission',
  ];

  Future<void> save() async {
    final s = widget.state;
    final n = name.text.trim();
    if (n.isEmpty) return setState(() => error = 'Give the vendor a name.');
    final clash = s.bizBook.vendors.any(
      (x) => x.id != v?.id && normalizeName(x.name) == normalizeName(n),
    );
    if (clash) return setState(() => error = 'There is already a "$n".');
    String? t(TextEditingController c) =>
        c.text.trim().isEmpty ? null : c.text.trim();
    final next = Vendor(
      id: v?.id ?? slugId('vendor', n),
      name: n,
      type: type,
      services: t(services),
      contact: t(contact),
      paymentDetails: t(pay),
      notes: t(notes),
      defaultTdsPct: readPct(tds.text) ?? 0,
      tdsSection: section,
    );
    await s.saveBiz(next);
    if (mounted) Navigator.of(context).pop(next);
  }

  Future<void> delete() async {
    final s = widget.state;
    final b = s.bizBook;
    if (b.lines.any((l) => l.vendorId == v!.id) ||
        b.payments.any((p) => p.vendorId == v!.id)) {
      return setState(
        () => error = 'They have cost lines or payments, so they stay.',
      );
    }
    if (!await _confirm(context, 'Delete ${v!.name}?')) return;
    await s.deleteBiz(v!);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => FormSheet(
    onSubmit: save,
    title: v == null ? 'New vendor' : 'Edit ${v!.name}',
    fields: [
      _error(error),
      LabeledField(
        label: 'Name',
        controller: name,
        fieldKey: const Key('vendorName'),
      ),
      LabeledPicker<String?>(
        label: 'Type',
        value: type,
        items: const {
          'Company': 'Company',
          'Agency': 'Agency',
          'Freelancer': 'Freelancer',
          null: 'Not set',
        },
        onChanged: (x) => setState(() => type = x),
      ),
      LabeledField(label: 'Services', controller: services),
      LabeledField(label: 'Phone / email', controller: contact),
      LabeledField(label: 'Payment details (UPI / bank)', controller: pay),
      Row(
        children: [
          Expanded(
            child: LabeledField(
              label: 'Usual TDS %',
              controller: tds,
              number: true,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: LabeledPicker<String?>(
              label: 'TDS section',
              value: sections.contains(section) ? section : null,
              items: {null: 'None', for (final x in sections) x: x},
              onChanged: (x) => setState(() => section = x),
            ),
          ),
        ],
      ),
      LabeledField(label: 'Notes', controller: notes),
    ],
    actions: _actions(
      context,
      onSave: save,
      onDelete: v == null ? null : delete,
    ),
  );
}

/// Vendor picker with "New vendor..." at the end.
class VendorPicker extends StatelessWidget {
  const VendorPicker({
    super.key,
    required this.state,
    required this.value,
    required this.onChanged,
    this.suggestName,
  });
  final AppState state;
  final String? value;
  final ValueChanged<String?> onChanged;

  /// A name from the bank entry for a new vendor ("Jibin").
  final String? suggestName;

  @override
  Widget build(BuildContext context) {
    final b = state.bizBook;
    return LabeledPicker<String?>(
      label: 'Vendor',
      value: value,
      items: {
        null: 'Choose',
        for (final v in b.vendors) v.id: v.name,
        '+new': suggestName == null
            ? 'New vendor...'
            : 'New vendor: $suggestName...',
      },
      onChanged: (v) async {
        if (v != '+new') return onChanged(v);
        final n = await askText(
          context,
          title: 'New vendor',
          label: 'Name',
          initial: suggestName ?? '',
        );
        if (n == null || n.trim().isEmpty || !context.mounted) return;
        final existing = b.vendors
            .where((x) => normalizeName(x.name) == normalizeName(n))
            .firstOrNull;
        if (existing != null) return onChanged(existing.id);
        final made = Vendor(id: slugId('vendor', n), name: n.trim());
        await state.saveBiz(made);
        onChanged(made.id);
      },
    );
  }
}

// -------------------------------------------------------------- cost line

Future<void> showLineEditor(
  BuildContext context,
  AppState state, {
  required String projectId,
  CostLine? line,
}) => showFormSheet(context, _LineEditor(state, projectId, line));

class _LineEditor extends StatefulWidget {
  const _LineEditor(this.state, this.projectId, this.l);
  final AppState state;
  final String projectId;
  final CostLine? l;
  @override
  State<_LineEditor> createState() => _LineEditorState();
}

class _LineEditorState extends State<_LineEditor> {
  late final l = widget.l;
  late final item = TextEditingController(text: l?.item ?? '');
  late final work = TextEditingController(text: l?.work ?? '');
  late final quote = TextEditingController(text: l?.quoteRef ?? '');
  late final cost = TextEditingController(text: _r(l?.cost));
  late final gst = TextEditingController(text: pctInput(l?.vendorGstPct ?? 0));
  late final markup = TextEditingController(
    text: pctInput(l?.markupPct ?? 0.4),
  );
  late final selling = TextEditingController(text: _r(l?.sellingOverride));
  late final notes = TextEditingController(text: l?.notes ?? '');
  late String? vendorId = l?.vendorId;
  late LineStatus status = l?.status ?? LineStatus.quoted;
  String? error;

  CostLine? _build() {
    if (vendorId == null || item.text.trim().isEmpty) return null;
    return CostLine(
      id: l?.id ?? newId(),
      projectId: widget.projectId,
      item: item.text.trim(),
      vendorId: vendorId!,
      work: work.text.trim().isEmpty ? null : work.text.trim(),
      quoteRef: quote.text.trim().isEmpty ? null : quote.text.trim(),
      status: status,
      cost: readMoney(cost.text) ?? 0,
      vendorGstPct: readPct(gst.text) ?? 0,
      markupPct: readPct(markup.text),
      sellingOverride: readMoney(selling.text),
      notes: notes.text.trim().isEmpty ? null : notes.text.trim(),
    );
  }

  Future<void> save() async {
    final next = _build();
    if (next == null) {
      return setState(() => error = 'A line needs an item and a vendor.');
    }
    await widget.state.saveBiz(next);
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> delete() async {
    final b = widget.state.bizBook;
    if (b.payments.any((p) => p.lineId == l!.id)) {
      return setState(
        () => error =
            'Payments are recorded against it. Set it to Dropped '
            'instead, or delete the payments first.',
      );
    }
    if (!await _confirm(context, 'Delete "${l!.item}"?')) return;
    await widget.state.deleteBiz(l!);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final preview = _build();
    void changed(_) => setState(() {});
    return FormSheet(
      onSubmit: save,
      title: l == null ? 'New cost line' : 'Edit cost line',
      subtitle: widget.state.bizBook.project(widget.projectId)?.code,
      fields: [
        _error(error),
        LabeledField(
          label: 'Line item',
          controller: item,
          fieldKey: const Key('lineItem'),
        ),
        VendorPicker(
          state: widget.state,
          value: vendorId,
          onChanged: (v) => setState(() => vendorId = v),
        ),
        LabeledField(label: 'Work done by this vendor', controller: work),
        Row(
          children: [
            Expanded(
              child: LabeledField(label: 'Quote ref', controller: quote),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: LabeledPicker<LineStatus>(
                label: 'Status',
                value: status,
                items: {for (final s in LineStatus.values) s: s.label},
                onChanged: (s) => setState(() => status = s),
              ),
            ),
          ],
        ),
        _Watch(
          controllers: [cost, gst, markup, selling],
          onChange: changed,
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: LabeledField(
                      label: 'Vendor cost (before GST)',
                      controller: cost,
                      number: true,
                      fieldKey: const Key('lineCost'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: LabeledField(
                      label: 'Vendor GST %',
                      controller: gst,
                      number: true,
                    ),
                  ),
                ],
              ),
              Row(
                children: [
                  Expanded(
                    child: LabeledField(
                      label: 'Markup %',
                      controller: markup,
                      number: true,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: LabeledField(
                      label: 'Selling price (to set it yourself)',
                      controller: selling,
                      number: true,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        if (preview != null)
          Preview([
            ('Selling price', moneyExact(preview.selling)),
            ('Margin', moneyExact(preview.margin)),
            ('Payable to vendor (with GST)', moneyExact(preview.payable)),
          ]),
        LabeledField(label: 'Notes', controller: notes),
      ],
      actions: _actions(
        context,
        onSave: save,
        onDelete: l == null ? null : delete,
      ),
    );
  }
}

/// Rebuilds the preview as you type.
class _Watch extends StatefulWidget {
  const _Watch({
    required this.controllers,
    required this.onChange,
    required this.child,
  });
  final List<TextEditingController> controllers;
  final ValueChanged<Object?> onChange;
  final Widget child;
  @override
  State<_Watch> createState() => _WatchState();
}

class _WatchState extends State<_Watch> {
  void _on() => widget.onChange(null);

  @override
  void initState() {
    super.initState();
    for (final c in widget.controllers) {
      c.addListener(_on);
    }
  }

  @override
  void dispose() {
    for (final c in widget.controllers) {
      c.removeListener(_on);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

// --------------------------------------------------------------- account

Future<void> showBizAccountEditor(
  BuildContext context,
  AppState state, {
  BizAccount? account,
}) => showFormSheet(context, _AccountEditor(state, account));

class _AccountEditor extends StatefulWidget {
  const _AccountEditor(this.state, this.a);
  final AppState state;
  final BizAccount? a;
  @override
  State<_AccountEditor> createState() => _AccountEditorState();
}

class _AccountEditorState extends State<_AccountEditor> {
  late final a = widget.a;
  late final name = TextEditingController(text: a?.name ?? '');
  late final holder = TextEditingController(text: a?.holder ?? '');
  late final bank = TextEditingController(text: a?.bank ?? '');
  late final last4 = TextEditingController(text: a?.last4 ?? '');
  late Ownership owner = a?.ownership ?? Ownership.own;
  late String? usedFor = a?.usedFor;
  late String? ledger = a?.ledgerAccountId;
  String? error;

  Future<void> save() async {
    final s = widget.state;
    final n = name.text.trim();
    if (n.isEmpty) return setState(() => error = 'Give it a nickname.');
    String? t(TextEditingController c) =>
        c.text.trim().isEmpty ? null : c.text.trim();
    await s.saveBiz(
      BizAccount(
        id: a?.id ?? slugId('bacc', n),
        name: n,
        holder: t(holder),
        ownership: owner,
        usedFor: usedFor,
        bank: t(bank),
        last4: t(last4),
        ledgerAccountId: owner == Ownership.company ? null : ledger,
      ),
    );
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> delete() async {
    final b = widget.state.bizBook;
    final id = a!.id;
    if (b.receipts.any((r) => r.accountId == id) ||
        b.payments.any((r) => r.accountId == id) ||
        b.expenses.any((r) => r.accountId == id) ||
        b.transfers.any((r) => r.fromId == id || r.toId == id)) {
      return setState(
        () => error = 'Money is recorded through it, so it stays.',
      );
    }
    if (!await _confirm(context, 'Delete ${a!.name}?')) return;
    await widget.state.deleteBiz(a!);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final companies = {...s.bizCompanies, ...s.book!.entities, ?usedFor};
    return FormSheet(
      onSubmit: save,
      title: a == null ? 'New business account' : 'Edit ${a!.name}',
      fields: [
        _error(error),
        LabeledField(label: 'Nickname', controller: name, hint: 'Bilal - HDFC'),
        LabeledField(label: 'Account holder', controller: holder),
        LabeledPicker<Ownership>(
          label: 'Whose is it',
          value: owner,
          items: const {
            Ownership.own: 'Mine',
            Ownership.company: 'A company\'s',
            Ownership.thirdParty: 'Someone else\'s (third party)',
          },
          onChanged: (v) => setState(() => owner = v),
        ),
        LabeledPicker<String?>(
          label: 'Mainly used for',
          value: usedFor,
          items: {null: 'Not set', for (final c in companies) c: c},
          onChanged: (v) => setState(() => usedFor = v),
        ),
        Row(
          children: [
            Expanded(
              child: LabeledField(label: 'Bank / UPI', controller: bank),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: LabeledField(label: 'Last 4 digits', controller: last4),
            ),
          ],
        ),
        if (owner != Ownership.company)
          LabeledPicker<String?>(
            label: 'Same account in my ledger',
            value: ledger,
            items: {
              null: 'Not in my ledger',
              for (final x in s.book!.accounts.where((x) => !x.archived))
                x.id: x.name,
            },
            onChanged: (v) => setState(() => ledger = v),
          ),
        if (owner != Ownership.company)
          muted(
            'When it is, business money through it shows in your personal '
            'balance too, and Ledger links keeps the two in step.',
          ),
      ],
      actions: _actions(
        context,
        onSave: save,
        onDelete: a == null ? null : delete,
      ),
    );
  }
}

// ---------------------------------------------------------------- receipt

Future<void> showReceiptEditor(
  BuildContext context,
  AppState state, {
  ClientReceipt? receipt,
  String? projectId,
  BizDraft? draft,
}) => showFormSheet(context, _ReceiptEditor(state, receipt, projectId, draft));

class _ReceiptEditor extends StatefulWidget {
  const _ReceiptEditor(this.state, this.r, this.projectId, this.draft);
  final AppState state;
  final ClientReceipt? r;
  final String? projectId;
  final BizDraft? draft;
  @override
  State<_ReceiptEditor> createState() => _ReceiptEditorState();
}

class _ReceiptEditorState extends State<_ReceiptEditor> {
  late final r = widget.r;
  late String? projectId =
      r?.projectId ?? widget.projectId ?? widget.draft?.projectId;
  late String? accountId = r?.accountId ?? widget.draft?.accountId;
  late DateTime date = r?.date ?? widget.draft?.date ?? widget.state.today;
  late final amount = TextEditingController(
    text: _r(r?.amount ?? widget.draft?.amount),
  );
  late final desc = TextEditingController(
    text: r?.description ?? widget.draft?.item ?? '',
  );
  late final invoice = TextEditingController(text: r?.invoiceNo ?? '');
  late final mode = TextEditingController(text: r?.mode ?? 'Bank Transfer');
  late final notes = TextEditingController(text: r?.notes ?? '');
  late final base = TextEditingController(text: _r(r?.invoiceBase));
  late final gst = TextEditingController(
    text: r == null ? '' : pctInput(r!.gstPct),
  );
  late final tds = TextEditingController(
    text: r == null ? '' : pctInput(r!.tdsPct),
  );
  String? error;

  Project? get project => widget.state.bizBook.project(projectId);

  ClientReceipt? _build() {
    final amt = readMoney(amount.text);
    if (projectId == null || accountId == null || amt == null) return null;
    final p = project;
    return ClientReceipt(
      id: r?.id ?? newId(),
      projectId: projectId!,
      date: date,
      amount: amt,
      accountId: accountId!,
      description: desc.text.trim(),
      invoiceNo: invoice.text.trim().isEmpty ? null : invoice.text.trim(),
      mode: mode.text.trim().isEmpty ? null : mode.text.trim(),
      notes: notes.text.trim().isEmpty ? null : notes.text.trim(),
      invoiceBase: readMoney(base.text) ?? _guessBase(amt, p),
      gstPct: readPct(gst.text) ?? p?.clientGstPct ?? 0,
      tdsPct: readPct(tds.text) ?? p?.tdsPct ?? 0,
      ledgerTxnIds: r?.ledgerTxnIds ?? const [],
    );
  }

  /// What the invoice was before GST, if the money came in net of TDS.
  Paise _guessBase(Paise received, Project? p) {
    final g = readPct(gst.text) ?? p?.clientGstPct ?? 0;
    final t = readPct(tds.text) ?? p?.tdsPct ?? 0;
    return roundRupee(received / (1 + g - t));
  }

  /// The tax sums from what's typed so far (no account needed): invoice
  /// before GST (typed, or worked out), GST, TDS, what should have come in,
  /// and how far off what came is.
  ({
    Paise base,
    bool guessed,
    Paise gst,
    Paise tds,
    Paise expected,
    Paise diff,
  })?
  _tax() {
    final amt = readMoney(amount.text);
    if (amt == null) return null;
    final p = project;
    final typed = readMoney(base.text);
    final b = typed ?? _guessBase(amt, p);
    final g = pctOf(b, readPct(gst.text) ?? p?.clientGstPct ?? 0);
    final t = pctOf(b, readPct(tds.text) ?? p?.tdsPct ?? 0);
    final expected = b + g - t;
    return (
      base: b,
      guessed: typed == null,
      gst: g,
      tds: t,
      expected: expected,
      diff: amt - expected,
    );
  }

  /// The line under "Invoice amount before GST".
  String _baseHelp() {
    final t = _tax();
    if (t == null) {
      return 'Leave this empty and Nectar works it out from the amount '
          'received, GST and TDS.';
    }
    if (t.guessed) {
      return 'Leave this empty and Nectar works it out: '
          '${moneyExact(t.base)} before GST.';
    }
    final sum =
        '${moneyExact(t.base)} + GST ${moneyExact(t.gst)} - TDS '
        '${moneyExact(t.tds)} = ${moneyExact(t.expected)}';
    if (t.diff.abs() < 100) return '$sum, the same as received.';
    return '$sum. ${moneyExact(t.diff.abs())} '
        '${t.diff > 0 ? 'more' : 'less'} came in than that.';
  }

  Future<void> save() async {
    final next = _build();
    if (next == null) {
      return setState(
        () => error = 'Pick the project and account, and enter the amount.',
      );
    }
    await widget.state.saveBiz(next);
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> delete() async {
    final everywhere = await _confirmMoneyDelete(context, r!.id, 'receipt');
    if (everywhere == null) return;
    await widget.state.deleteBiz(r!, alsoLedger: everywhere);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.state.bizBook;
    final x = _tax();
    return FormSheet(
      onSubmit: save,
      title: r == null
          ? 'Money in from a client'
          : _tagging(widget.state, r?.id)
          ? 'This was money from a client'
          : 'Edit receipt',
      fields: [
        _error(error),
        LabeledPicker<String?>(
          label: 'Project',
          value: projectId,
          items: {null: 'Choose', ..._projects(b)},
          onChanged: (v) => setState(() => projectId = v),
        ),
        DateField(
          label: 'Date',
          value: date,
          onChanged: (v) => setState(() => date = v ?? date),
        ),
        _Watch(
          controllers: [amount, base, gst, tds],
          onChange: (_) => setState(() {}),
          child: Column(
            children: [
              LabeledField(
                label: 'Amount received',
                controller: amount,
                number: true,
                fieldKey: const Key('receiptAmount'),
              ),
              TaxFold(
                summary: x == null
                    ? 'GST and TDS from the project'
                    : 'Invoice ${moneyExact(x.base)} + GST ${moneyExact(x.gst)}'
                          ' - TDS ${moneyExact(x.tds)}'
                          '${x.diff.abs() < 100 ? '' : ' · ${moneyExact(x.diff)} off'}',
                children: [
                  LabeledField(
                    label: 'Invoice amount before GST',
                    controller: base,
                    number: true,
                    help: _baseHelp(),
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: LabeledField(
                          label:
                              'GST % (project: ${pct(project?.clientGstPct ?? 0)})',
                          controller: gst,
                          number: true,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: LabeledField(
                          label:
                              'TDS % (project: ${pct(project?.tdsPct ?? 0)})',
                          controller: tds,
                          number: true,
                        ),
                      ),
                    ],
                  ),
                  if (x != null)
                    Preview([
                      ('Invoice before GST', moneyExact(x.base)),
                      ('GST', moneyExact(x.gst)),
                      ('TDS the client kept', moneyExact(x.tds)),
                      ('Expected in the bank', moneyExact(x.expected)),
                      ('Difference from what came', moneyExact(x.diff)),
                    ]),
                ],
              ),
            ],
          ),
        ),
        LabeledPicker<String?>(
          label: 'Received into',
          value: accountId,
          items: {null: 'Choose', ..._accounts(b)},
          onChanged: (v) => setState(() => accountId = v),
        ),
        LabeledField(label: 'Description / milestone', controller: desc),
        Row(
          children: [
            Expanded(
              child: LabeledField(label: 'Invoice no.', controller: invoice),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: LabeledField(label: 'Mode', controller: mode),
            ),
          ],
        ),
        LabeledField(label: 'Notes', controller: notes),
        LedgerNote(state: widget.state, accountIds: [accountId]),
        if (r != null)
          FilesStrip(
            state: widget.state,
            owner: ownerKeyFor('breceipt', r!.id),
          ),
      ],
      actions: _actions(
        context,
        onSave: save,
        onDelete: r == null || _tagging(widget.state, r?.id) ? null : delete,
      ),
    );
  }
}

// --------------------------------------------------------- vendor payment

Future<void> showPaymentEditor(
  BuildContext context,
  AppState state, {
  VendorPayment? payment,
  String? projectId,
  String? lineId,
  BizDraft? draft,
  String? newVendor,
}) => showFormSheet(
  context,
  _PaymentEditor(state, payment, projectId, lineId, draft, newVendor),
);

/// A ledger entry not tagged yet, shown as a record to fill in.
bool _tagging(AppState s, String? id) {
  final t = txnIdOf(id ?? '');
  if (t == null) return false;
  return s.book!.txns.where((x) => x.id == t).firstOrNull?.business == null;
}

class _PaymentEditor extends StatefulWidget {
  const _PaymentEditor(
    this.state,
    this.p,
    this.projectId,
    this.lineId,
    this.draft,
    this.newVendor,
  );
  final AppState state;
  final VendorPayment? p;
  final String? projectId;
  final String? lineId;
  final BizDraft? draft;
  final String? newVendor;
  @override
  State<_PaymentEditor> createState() => _PaymentEditorState();
}

class _PaymentEditorState extends State<_PaymentEditor> {
  late final p = widget.p;
  late final _line0 = widget.state.bizBook.line(
    p?.lineId ?? widget.lineId ?? widget.draft?.lineId,
  );
  late String? projectId =
      p?.projectId ??
      widget.projectId ??
      _line0?.projectId ??
      widget.draft?.projectId;
  late String? vendorId =
      (p?.vendorId.isEmpty ?? true ? null : p!.vendorId) ??
      _line0?.vendorId ??
      widget.draft?.vendorId;
  late String? lineId = _line0?.id;
  late String? accountId = p?.accountId ?? widget.draft?.accountId;
  late DateTime date = p?.date ?? widget.draft?.date ?? widget.state.today;

  /// In your ledger: the bank amount is what's known.
  late final inLedger = p != null && txnIdOf(p!.id) != null;
  late final tagging = _tagging(widget.state, p?.id);

  /// Typed as the amount paid in the bank (net), or the base before GST.
  late bool byNet = p == null || inLedger;
  late final amount = TextEditingController(
    text: p == null
        ? _r(widget.draft?.amount)
        : byNet
        ? _r(p!.net)
        : _r(p!.base),
  );
  late final share = TextEditingController();
  late final gst = TextEditingController(
    text: pctInput(p?.gstPct ?? _lineGst(_line0)),
  );
  late final tds = TextEditingController(
    text: pctInput(
      p?.tdsPct ?? widget.state.bizBook.vendor(vendorId)?.defaultTdsPct ?? 0,
    ),
  );
  late final milestone = TextEditingController(
    text: p?.milestone ?? widget.draft?.item ?? '',
  );
  late final invoice = TextEditingController(text: p?.vendorInvoiceNo ?? '');
  late final notes = TextEditingController(text: p?.notes ?? '');
  String? error;

  static double _lineGst(CostLine? l) =>
      l == null || l.cost == 0 ? 0 : l.payable / l.cost - 1;

  CostLine? get line => widget.state.bizBook.line(lineId);

  /// The base before GST from what was typed.
  Paise? _base() {
    final sh = readPct(share.text);
    if (sh != null && line != null) return roundRupee(line!.cost * sh);
    final a = readMoney(amount.text);
    if (a == null) return null;
    if (!byNet) return a;
    final g = readPct(gst.text) ?? 0;
    final t = readPct(tds.text) ?? 0;
    // net = base + GST - TDS, each rounded to the rupee.
    var base = roundRupee(a / (1 + g - t));
    for (final d in [0, 100, -100, 200, -200]) {
      final b = base + d;
      if (b + pctOf(b, g) - pctOf(b, t) == a) {
        base = b;
        break;
      }
    }
    return base;
  }

  VendorPayment? _build() {
    final base = _base();
    if (vendorId == null || accountId == null) return null;
    if (base == null) return null;
    return VendorPayment(
      id: p?.id ?? newId(),
      projectId: projectId,
      date: date,
      vendorId: vendorId!,
      lineId: lineId,
      milestone: milestone.text.trim().isEmpty ? null : milestone.text.trim(),
      base: base,
      gstPct: readPct(gst.text) ?? 0,
      tdsPct: readPct(tds.text) ?? 0,
      accountId: accountId!,
      vendorInvoiceNo: invoice.text.trim().isEmpty ? null : invoice.text.trim(),
      notes: notes.text.trim().isEmpty ? null : notes.text.trim(),
      ledgerTxnIds: p?.ledgerTxnIds ?? const [],
    );
  }

  Future<void> save() async {
    final next = _build();
    if (next == null) {
      return setState(
        () => error = 'Pick the vendor and account, and enter the amount.',
      );
    }
    await widget.state.saveBiz(next);
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> delete() async {
    final everywhere = await _confirmMoneyDelete(context, p!.id, 'payment');
    if (everywhere == null) return;
    await widget.state.deleteBiz(p!, alsoLedger: everywhere);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.state.bizBook;
    final lines = b.lines
        .where(
          (l) =>
              l.projectId == projectId &&
              (vendorId == null || l.vendorId == vendorId),
        )
        .toList();
    final x = _build();
    final lf = line == null ? null : widget.state.biz.lines[line!.id];
    return FormSheet(
      onSubmit: save,
      title: p == null
          ? 'Pay a vendor'
          : tagging
          ? 'This was a vendor payment'
          : 'Edit vendor payment',
      fields: [
        _error(error),
        LabeledPicker<String?>(
          label: 'Project',
          value: projectId,
          items: {null: 'Not set up yet (advance)', ..._projects(b)},
          onChanged: (v) => setState(() {
            projectId = v;
            lineId = null;
          }),
        ),
        if (projectId == null)
          muted(
            'Paid before the work was set up. It counts as an advance to the '
            'vendor until you give it a project.',
          ),
        VendorPicker(
          state: widget.state,
          value: vendorId,
          suggestName: widget.newVendor,
          onChanged: (v) => setState(() {
            vendorId = v;
            lineId = null;
            final t = b.vendor(v)?.defaultTdsPct;
            if (t != null) tds.text = pctInput(t);
          }),
        ),
        if (projectId != null)
          LabeledPicker<String?>(
            label: 'For cost line',
            value: lines.any((l) => l.id == lineId) ? lineId : null,
            items: {
              null: 'Not tied to a line',
              for (final l in lines) l.id: '${l.item} (${l.status.label})',
              if (vendorId != null) '+new': 'New line for this vendor...',
            },
            onChanged: (v) async {
              if (v == '+new') {
                final made = await _newLine(
                  context,
                  widget.state,
                  projectId!,
                  vendorId!,
                );
                if (made != null) {
                  setState(() {
                    lineId = made;
                    gst.text = pctInput(_lineGst(line));
                  });
                }
                return;
              }
              setState(() {
                lineId = v;
                gst.text = pctInput(_lineGst(line));
              });
            },
          ),
        if (lf != null)
          muted(
            'Line: payable ${money(lf.line.payable)}, paid ${money(lf.paid)}'
            '${lf.balance == null ? '' : ', left ${money(lf.balance!)}'}',
          ),
        const SizedBox(height: 8),
        DateField(
          label: 'Date',
          value: date,
          onChanged: (v) => setState(() => date = v ?? date),
        ),
        _Watch(
          controllers: [amount, share, gst, tds],
          onChange: (_) => setState(() {}),
          child: Column(
            children: [
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: true, label: Text('Paid (bank)')),
                  ButtonSegment(value: false, label: Text('Before GST')),
                ],
                selected: {byNet},
                onSelectionChanged: (v) => setState(() => byNet = v.single),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: LabeledField(
                      label: byNet ? 'Amount paid' : 'Base amount',
                      controller: amount,
                      number: true,
                      fieldKey: const Key('payAmount'),
                    ),
                  ),
                  if (line != null) ...[
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 2,
                      child: LabeledField(
                        label: 'or % of line',
                        controller: share,
                        number: true,
                      ),
                    ),
                  ],
                ],
              ),
              TaxFold(
                summary: x == null
                    ? 'GST ${gst.text}% · TDS ${tds.text}%'
                    : 'Bill ${moneyExact(x.gross)} (GST ${moneyExact(x.gst)})'
                          '${x.tds == 0 ? '' : ' · you hold TDS ${moneyExact(x.tds)}'}',
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: LabeledField(
                          label: 'GST %',
                          controller: gst,
                          number: true,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: LabeledField(
                          label: 'TDS you hold %',
                          controller: tds,
                          number: true,
                        ),
                      ),
                    ],
                  ),
                  if (x != null)
                    Preview([
                      ('Base', moneyExact(x.base)),
                      ('GST', moneyExact(x.gst)),
                      ('Gross (counts against the line)', moneyExact(x.gross)),
                      ('TDS you hold', moneyExact(x.tds)),
                      ('Paid from the bank', moneyExact(x.net)),
                    ]),
                ],
              ),
            ],
          ),
        ),
        LabeledPicker<String?>(
          label: 'Paid from',
          value: accountId,
          items: {null: 'Choose', ..._accounts(b)},
          onChanged: (v) => setState(() => accountId = v),
        ),
        Row(
          children: [
            Expanded(
              child: LabeledField(
                label: 'Milestone / ref',
                controller: milestone,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: LabeledField(
                label: 'Vendor invoice no.',
                controller: invoice,
              ),
            ),
          ],
        ),
        LabeledField(label: 'Notes', controller: notes),
        LedgerNote(state: widget.state, accountIds: [accountId]),
        if (p != null)
          FilesStrip(state: widget.state, owner: ownerKeyFor('bpay', p!.id)),
      ],
      actions: _actions(
        context,
        onSave: save,
        onDelete: p == null || tagging ? null : delete,
      ),
    );
  }
}

/// A new approved cost line for a vendor, named in one step (e.g.
/// "Development"). Its cost can be filled in later on the project.
Future<String?> _newLine(
  BuildContext context,
  AppState s,
  String projectId,
  String vendorId,
) async {
  final n = await askText(
    context,
    title: 'New cost line',
    label: 'What the vendor does (e.g. Development)',
  );
  if (n == null || n.trim().isEmpty) return null;
  final l = CostLine(
    id: newId(),
    projectId: projectId,
    item: n.trim(),
    vendorId: vendorId,
    status: LineStatus.approved,
  );
  await s.saveBiz(l);
  return l.id;
}

// --------------------------------------------------------------- transfer

Future<void> showTransferEditor(
  BuildContext context,
  AppState state, {
  BizTransfer? transfer,
  BizDraft? draft,
}) => showFormSheet(context, _TransferEditor(state, transfer, draft));

class _TransferEditor extends StatefulWidget {
  const _TransferEditor(this.state, this.t, this.draft);
  final AppState state;
  final BizTransfer? t;
  final BizDraft? draft;
  @override
  State<_TransferEditor> createState() => _TransferEditorState();
}

class _TransferEditorState extends State<_TransferEditor> {
  late final t = widget.t;
  late String? from = t?.fromId ?? widget.draft?.accountId;
  late String? to = t?.toId ?? widget.draft?.toAccountId;
  late String? projectId = t?.projectId ?? widget.draft?.projectId;
  late DateTime date = t?.date ?? widget.draft?.date ?? widget.state.today;
  late final amount = TextEditingController(
    text: _r(t?.amount ?? widget.draft?.amount),
  );
  late final notes = TextEditingController(text: t?.notes ?? '');
  String? error;

  Future<void> save() async {
    final a = readMoney(amount.text);
    if (from == null || to == null || a == null || from == to) {
      return setState(
        () => error = 'Pick two different accounts and enter the amount.',
      );
    }
    await widget.state.saveBiz(
      BizTransfer(
        id: t?.id ?? newId(),
        date: date,
        fromId: from!,
        toId: to!,
        amount: a,
        projectId: projectId,
        notes: notes.text.trim().isEmpty ? null : notes.text.trim(),
        ledgerTxnIds: t?.ledgerTxnIds ?? const [],
      ),
    );
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> delete() async {
    final everywhere = await _confirmMoneyDelete(context, t!.id, 'transfer');
    if (everywhere == null) return;
    await widget.state.deleteBiz(t!, alsoLedger: everywhere);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.state.bizBook;
    return FormSheet(
      onSubmit: save,
      title: t == null ? 'Move money between accounts' : 'Edit transfer',
      fields: [
        _error(error),
        DateField(
          label: 'Date',
          value: date,
          onChanged: (v) => setState(() => date = v ?? date),
        ),
        LabeledPicker<String?>(
          label: 'From',
          value: from,
          items: {null: 'Choose', ..._accounts(b)},
          onChanged: (v) => setState(() => from = v),
        ),
        LabeledPicker<String?>(
          label: 'To',
          value: to,
          items: {null: 'Choose', ..._accounts(b)},
          onChanged: (v) => setState(() => to = v),
        ),
        LabeledField(label: 'Amount', controller: amount, number: true),
        LabeledPicker<String?>(
          label: 'Project (optional)',
          value: projectId,
          items: {null: 'None', ..._projects(b)},
          onChanged: (v) => setState(() => projectId = v),
        ),
        LabeledField(label: 'Notes', controller: notes),
        LedgerNote(state: widget.state, accountIds: [from, to]),
      ],
      actions: _actions(
        context,
        onSave: save,
        onDelete: t == null ? null : delete,
      ),
    );
  }
}

// ---------------------------------------------------------------- expense

Future<void> showExpenseEditor(
  BuildContext context,
  AppState state, {
  ProjectExpense? expense,
  String? projectId,
  BizDraft? draft,
}) => showFormSheet(context, _ExpenseEditor(state, expense, projectId, draft));

class _ExpenseEditor extends StatefulWidget {
  const _ExpenseEditor(this.state, this.e, this.projectId, this.draft);
  final AppState state;
  final ProjectExpense? e;
  final String? projectId;
  final BizDraft? draft;
  @override
  State<_ExpenseEditor> createState() => _ExpenseEditorState();
}

class _ExpenseEditorState extends State<_ExpenseEditor> {
  late final e = widget.e;
  late String? projectId =
      e?.projectId ?? widget.projectId ?? widget.draft?.projectId;
  late String? accountId = e?.accountId ?? widget.draft?.accountId;
  late String? category = e?.category;
  late DateTime date = e?.date ?? widget.draft?.date ?? widget.state.today;
  late bool billable = e?.billable ?? false;
  late bool reimbursed = e?.reimbursed ?? false;
  late final item = TextEditingController(
    text: e?.item ?? widget.draft?.item ?? '',
  );
  late final amount = TextEditingController(
    text: _r(e?.amount ?? widget.draft?.amount),
  );
  late final paidBy = TextEditingController(text: e?.paidBy ?? 'Bilal');
  late final notes = TextEditingController(text: e?.notes ?? '');
  String? error;

  Future<void> save() async {
    final a = readMoney(amount.text);
    if (projectId == null || accountId == null || a == null) {
      return setState(
        () => error = 'Pick the project and account, and enter the amount.',
      );
    }
    await widget.state.saveBiz(
      ProjectExpense(
        id: e?.id ?? newId(),
        projectId: projectId!,
        date: date,
        item: item.text.trim(),
        category: category,
        amount: a,
        billable: billable,
        accountId: accountId!,
        paidBy: paidBy.text.trim().isEmpty ? null : paidBy.text.trim(),
        reimbursed: reimbursed,
        notes: notes.text.trim().isEmpty ? null : notes.text.trim(),
        ledgerTxnIds: e?.ledgerTxnIds ?? const [],
      ),
    );
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> delete() async {
    final everywhere = await _confirmMoneyDelete(context, e!.id, 'expense');
    if (everywhere == null) return;
    await widget.state.deleteBiz(e!, alsoLedger: everywhere);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.state.bizBook;
    final cats = {...b.expenseCategories, ?category};
    return FormSheet(
      onSubmit: save,
      title: e == null
          ? 'Project expense'
          : _tagging(widget.state, e?.id)
          ? 'This was a project expense'
          : 'Edit expense',
      subtitle: 'Travel, software, printing: costs that aren\'t a vendor bill',
      fields: [
        _error(error),
        LabeledPicker<String?>(
          label: 'Project',
          value: projectId,
          items: {null: 'Choose', ..._projects(b)},
          onChanged: (v) => setState(() => projectId = v),
        ),
        DateField(
          label: 'Date',
          value: date,
          onChanged: (v) => setState(() => date = v ?? date),
        ),
        LabeledField(label: 'What for', controller: item),
        LabeledPicker<String?>(
          label: 'Category',
          value: category,
          items: {null: 'Not set', for (final c in cats) c: c},
          onChanged: (v) => setState(() => category = v),
        ),
        LabeledField(
          label: 'Amount',
          controller: amount,
          number: true,
          fieldKey: const Key('expenseAmount'),
        ),
        LabeledPicker<String?>(
          label: 'Paid from',
          value: accountId,
          items: {null: 'Choose', ..._accounts(b)},
          onChanged: (v) => setState(() => accountId = v),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: billable,
          onChanged: (v) => setState(() => billable = v),
          title: const Text('Bill it to the client'),
          subtitle: const Text(
            'Added to what they pay; otherwise it comes '
            'out of your margin.',
          ),
        ),
        LabeledField(label: 'Paid by', controller: paidBy),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: reimbursed,
          onChanged: (v) => setState(() => reimbursed = v),
          title: const Text('Reimbursed'),
        ),
        LabeledField(label: 'Notes', controller: notes),
        LedgerNote(state: widget.state, accountIds: [accountId]),
        if (e != null)
          FilesStrip(
            state: widget.state,
            owner: ownerKeyFor('bexpense', e!.id),
          ),
      ],
      actions: _actions(
        context,
        onSave: save,
        onDelete: e == null || _tagging(widget.state, e?.id) ? null : delete,
      ),
    );
  }
}

// --------------------------------------------------------------- document

Future<void> showDocEditor(
  BuildContext context,
  AppState state, {
  BizDocument? doc,
  required String projectId,
  DocType? type,
}) => showFormSheet(context, _DocEditor(state, doc, projectId, type));

class _DocEditor extends StatefulWidget {
  const _DocEditor(this.state, this.d, this.projectId, this.type);
  final AppState state;
  final BizDocument? d;
  final String projectId;
  final DocType? type;
  @override
  State<_DocEditor> createState() => _DocEditorState();
}

class _DocEditorState extends State<_DocEditor> {
  late final d = widget.d;
  late DocType type = d?.type ?? widget.type ?? DocType.quote;
  late DateTime? date = d?.date ?? widget.state.today;
  late String? vendorId = d?.vendorId;

  /// When the client should pay an invoice: 30 days after it by default.
  late DateTime? due =
      d?.dueDate ??
      (type == DocType.invoice && date != null
          ? date!.add(const Duration(days: 30))
          : null);
  late final number = TextEditingController(text: d?.number ?? '');
  late final amount = TextEditingController(text: _r(d?.amount));
  late final notes = TextEditingController(text: d?.notes ?? '');
  String? error;

  bool get forVendor =>
      type == DocType.vendorQuote || type == DocType.vendorInvoice;

  /// Known before saving, so the file can be attached right away.
  late final String docId = d?.id ?? newId();
  bool saved = false;

  @override
  void dispose() {
    // Closed without saving a new document: its files go too.
    if (!saved && d == null) {
      final s = widget.state;
      for (final a in s.book!.filesFor('bdoc:$docId')) {
        s.files.remove(a);
      }
    }
    super.dispose();
  }

  Future<void> save() async {
    if (number.text.trim().isEmpty) {
      return setState(() => error = 'Enter the document number.');
    }
    saved = true;
    await widget.state.saveBiz(
      BizDocument(
        id: docId,
        projectId: widget.projectId,
        type: type,
        number: number.text.trim(),
        date: date,
        amount: readMoney(amount.text),
        vendorId: forVendor ? vendorId : null,
        notes: notes.text.trim().isEmpty ? null : notes.text.trim(),
        dueDate: type == DocType.invoice ? due : null,
      ),
    );
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> delete() async {
    if (!await _confirm(context, 'Delete ${d!.type.label} ${d!.number}?')) {
      return;
    }
    await widget.state.deleteBiz(d!);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => FormSheet(
    onSubmit: save,
    title: d == null ? 'Track a document' : 'Edit document',
    subtitle:
        'Quote, PO, PI or invoice made outside Nectar: keep its number '
        'here.',
    fields: [
      _error(error),
      LabeledPicker<DocType>(
        label: 'Type',
        value: type,
        items: {for (final t in DocType.values) t: t.label},
        onChanged: (v) => setState(() {
          type = v;
          if (v == DocType.invoice && due == null && date != null) {
            due = date!.add(const Duration(days: 30));
          }
        }),
      ),
      LabeledField(label: 'Number', controller: number, hint: 'INV-000110'),
      DateField(
        label: 'Date',
        value: date,
        optional: true,
        onChanged: (v) => setState(() {
          // Keep the due date the same number of days after.
          if (v != null && date != null && due != null) {
            due = v.add(due!.difference(date!));
          }
          date = v;
        }),
      ),
      if (type == DocType.invoice)
        DateField(
          key: const Key('dueDate'),
          label: 'Client should pay by',
          value: due,
          optional: true,
          onChanged: (v) => setState(() => due = v),
        ),
      LabeledField(label: 'Amount', controller: amount, number: true),
      if (forVendor)
        VendorPicker(
          state: widget.state,
          value: vendorId,
          onChanged: (v) => setState(() => vendorId = v),
        ),
      LabeledField(label: 'Notes', controller: notes),
      const SizedBox(height: 4),
      FilesStrip(
        key: const Key('docFiles'),
        state: widget.state,
        owner: 'bdoc:$docId',
        label: 'The document (PDF, Word, photo)',
      ),
    ],
    actions: _actions(
      context,
      onSave: save,
      onDelete: d == null ? null : delete,
    ),
  );
}

/// GST and TDS, folded away until you need them. The summary line says
/// what Nectar worked out.
class TaxFold extends StatelessWidget {
  const TaxFold({super.key, required this.summary, required this.children});
  final String summary;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Material(
      color: NColors.field,
      borderRadius: BorderRadius.circular(8),
      child: ExpansionTile(
        key: const Key('taxFold'),
        shape: const Border(),
        collapsedShape: const Border(),
        tilePadding: const EdgeInsets.symmetric(horizontal: 12),
        childrenPadding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
        title: const Text('Tax details', style: TextStyle(fontSize: 13)),
        subtitle: Text(
          summary,
          style: TextStyle(fontSize: 12, color: NColors.muted),
        ),
        children: children,
      ),
    ),
  );
}

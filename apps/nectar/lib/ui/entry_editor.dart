import 'package:material_ui/material_ui.dart';
import 'package:nectar_core/nectar_core.dart';

import '../state/app_state.dart';
import 'form_sheet.dart';
import 'format.dart';
import 'theme.dart';
import 'widgets.dart';

/// The confirm card: shows what Nectar understood, lets you change any field,
/// and saves. Used for quick add, editing and fixing held-back rows.
class EntryEditor extends StatefulWidget {
  const EntryEditor({
    super.key,
    required this.state,
    required this.draft,
    required this.onSave,
    this.title = 'New entry',
    this.heard,
    this.onDelete,
    this.saveLabel = 'Save entry',
  });

  final AppState state;
  final Draft draft;
  final String title;

  /// The sentence that was typed or spoken, shown at the top.
  final String? heard;
  final Future<List<Issue>> Function(Draft) onSave;
  final Future<void> Function()? onDelete;
  final String saveLabel;

  /// Opens the editor as a dialog. Returns true when something was saved.
  static Future<bool?> show(
    BuildContext context, {
    required AppState state,
    required Draft draft,
    required Future<List<Issue>> Function(Draft) onSave,
    String title = 'New entry',
    String? heard,
    Future<void> Function()? onDelete,
    String saveLabel = 'Save entry',
  }) {
    final editor = EntryEditor(
      state: state,
      draft: draft,
      onSave: onSave,
      title: title,
      heard: heard,
      onDelete: onDelete,
      saveLabel: saveLabel,
    );
    // Full screen on a phone, a centred card on the Mac.
    final phone = MediaQuery.sizeOf(context).width < 720;
    return showDialog<bool>(
      context: context,
      builder: (_) => phone
          ? Dialog.fullscreen(child: KeyboardSafe(child: editor))
          : Dialog(
              insetPadding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: 560,
                  maxHeight: 760,
                ),
                child: editor,
              ),
            ),
    );
  }

  @override
  State<EntryEditor> createState() => _EntryEditorState();
}

class _EntryEditorState extends State<EntryEditor> {
  late final Draft d = widget.draft;
  late final TextEditingController amount = TextEditingController(
    text: d.amount == null ? '' : amountInput(d.amount!),
  );
  late final TextEditingController description = TextEditingController(
    text: d.description,
  );
  late final Set<String> check = d.toCheck.toSet();
  List<Issue> issues = const [];
  bool saving = false;

  NectarBook get book => widget.state.book!;

  @override
  void dispose() {
    amount.dispose();
    description.dispose();
    super.dispose();
  }

  void touch(String field, VoidCallback change) => setState(() {
    change();
    check.remove(field);
    issues = issues.where((i) => i.field != field).toList();
  });

  Future<void> save() async {
    final v = evaluateArithmetic(amount.text);
    d.amount = v == null ? null : rupeesToPaise(v);
    d.description = description.text.trim();
    setState(() => saving = true);
    final result = await widget.onSave(d);
    if (!mounted) return;
    setState(() {
      saving = false;
      issues = result;
    });
    if (result.isEmpty) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final showCategory = !{
      TxnType.transfer,
      TxnType.gotBack,
      TxnType.borrowed,
    }.contains(d.type);
    final showEntity = d.type != TxnType.transfer;
    final showParty = d.type.needsParty || d.partyId != null;
    final showClaim =
        d.type == TxnType.expense &&
        d.entity != null &&
        normalizeName(d.entity!) != 'personal';

    final phone = MediaQuery.sizeOf(context).width < 720;
    return Column(
      mainAxisSize: phone ? MainAxisSize.max : MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 12, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  widget.title,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Close',
                onPressed: () => Navigator.of(context).pop(false),
                icon: const Icon(Icons.close, size: 20),
              ),
            ],
          ),
        ),
        Flexible(
          fit: phone ? FlexFit.tight : FlexFit.loose,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.heard != null && widget.heard!.trim().isNotEmpty)
                  Panel(
                    padding: const EdgeInsets.all(12),
                    color: NColors.ground,
                    child: Row(
                      children: [
                        const Icon(
                          Icons.short_text,
                          size: 18,
                          color: NColors.accent,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            '“${widget.heard!.trim()}”',
                            style: const TextStyle(fontSize: 14),
                          ),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 14),
                _typePicker(),
                const SizedBox(height: 14),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      flex: 3,
                      child: _field(
                        'amount',
                        TextField(
                          key: const Key('amount'),
                          controller: amount,
                          autofocus: d.amount == null,
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                          ),
                          decoration: _deco(
                            'Amount (₹)',
                            'amount',
                            hint: 'e.g. 21600 or 240+390',
                          ),
                          onChanged: (_) => touch('amount', () {}),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(flex: 2, child: _datePicker()),
                  ],
                ),
                const SizedBox(height: 12),
                _accountPicker(
                  'account',
                  d.type == TxnType.transfer ? 'From account' : 'Account',
                  d.accountId,
                  (v) => touch('account', () => d.accountId = v),
                ),
                if (d.type == TxnType.transfer) ...[
                  const SizedBox(height: 12),
                  _accountPicker(
                    'toAccount',
                    'To account',
                    d.toAccountId,
                    (v) => touch('toAccount', () => d.toAccountId = v),
                  ),
                ],
                const SizedBox(height: 12),
                TextField(
                  key: const Key('description'),
                  controller: description,
                  decoration: _deco('Description', 'description'),
                ),
                if (showCategory) ...[
                  const SizedBox(height: 12),
                  _dropdown<String>('category', 'Category', d.category, {
                    for (final c in book.categories) c.name: c.name,
                    if (d.category != null &&
                        !book.categories.any((c) => c.name == d.category))
                      d.category!: d.category!,
                  }, (v) => touch('category', () => d.category = v)),
                ],
                if (showEntity) ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: _dropdown<String>(
                          'entity',
                          'Company',
                          d.entity,
                          {
                            // A replaced company (C4B after the switch) is
                            // only offered for older dates.
                            for (final e in book.entitiesOn(d.date)) e: e,
                            if (d.entity != null &&
                                !book.entitiesOn(d.date).contains(d.entity))
                              d.entity!: d.entity!,
                          },
                          (v) => touch('entity', () {
                            d.entity = v;
                            if (d.type == TxnType.expense &&
                                v != null &&
                                normalizeName(v) != 'personal' &&
                                d.claim == Claim.none) {
                              d.claim = Claim.toClaim;
                            }
                            if (v == null || normalizeName(v) == 'personal') {
                              d.claim = Claim.none;
                            }
                          }),
                        ),
                      ),
                    ],
                  ),
                  if (showClaim) ...[
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        const Text(
                          'Claim back',
                          style: TextStyle(fontSize: 13, color: NColors.muted),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final c in Claim.values)
                                ChoiceChip(
                                  key: Key('claim-${c.name}'),
                                  label: Text(c.label),
                                  selected: d.claim == c,
                                  visualDensity: VisualDensity.compact,
                                  onSelected: (_) =>
                                      touch('claim', () => d.claim = c),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
                if (showParty) ...[
                  const SizedBox(height: 12),
                  _dropdown<String>('party', 'Person or party', d.partyId, {
                    for (final p in book.parties)
                      if (!p.archived || p.id == d.partyId) p.id: p.name,
                  }, (v) => touch('party', () => d.partyId = v)),
                ],
                const SizedBox(height: 16),
                _willUpdate(),
                if (issues.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Panel(
                    padding: const EdgeInsets.all(12),
                    color: NColors.warnTint,
                    borderColor: NColors.warnBorder,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final i in issues)
                          Text(
                            i.message,
                            style: const TextStyle(
                              color: NColors.warn,
                              fontSize: 13,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        const Divider(),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
          child: Row(
            children: [
              if (widget.onDelete != null && phone)
                IconButton(
                  tooltip: 'Delete',
                  onPressed: saving
                      ? null
                      : () async {
                          final nav = Navigator.of(context);
                          await widget.onDelete!();
                          nav.pop(true);
                        },
                  icon: const Icon(Icons.delete_outline, color: NColors.danger),
                ),
              if (widget.onDelete != null && !phone)
                TextButton.icon(
                  onPressed: saving
                      ? null
                      : () async {
                          final nav = Navigator.of(context);
                          await widget.onDelete!();
                          nav.pop(true);
                        },
                  icon: const Icon(
                    Icons.delete_outline,
                    size: 18,
                    color: NColors.danger,
                  ),
                  label: const Text(
                    'Delete',
                    style: TextStyle(color: NColors.danger),
                  ),
                ),
              if (!phone) ...[
                const Spacer(),
                OutlinedButton(
                  onPressed: () => Navigator.of(context).pop(false),
                  child: const Text('Cancel'),
                ),
                const SizedBox(width: 10),
              ] else
                const SizedBox(width: 8),
              // On a phone the save button fills the width, thumb-sized.
              Expanded(
                flex: phone ? 1 : 0,
                child: FilledButton(
                  key: const Key('save'),
                  style: phone
                      ? FilledButton.styleFrom(minimumSize: const Size(0, 52))
                      : null,
                  onPressed: saving ? null : save,
                  child: Text(widget.saveLabel),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ------------------------------------------------------------ pieces

  InputDecoration _deco(String label, String field, {String? hint}) {
    final flagged =
        check.contains(field) || issues.any((i) => i.field == field);
    return InputDecoration(
      labelText: label,
      hintText: hint,
      helperText: flagged ? 'Check this' : null,
      helperStyle: const TextStyle(color: NColors.warn, fontSize: 11),
      enabledBorder: flagged
          ? OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(
                color: Color(0xFFE0B252),
                width: 1.5,
              ),
            )
          : null,
    );
  }

  Widget _field(String name, Widget child) => child;

  Widget _typePicker() => Wrap(
    spacing: 6,
    runSpacing: 6,
    children: [
      for (final t in TxnType.values)
        ChoiceChip(
          label: Text(t.label),
          selected: d.type == t,
          showCheckmark: false,
          selectedColor: NColors.accentTint,
          labelStyle: TextStyle(
            fontSize: 13,
            color: d.type == t ? NColors.accentDark : NColors.ink,
            fontWeight: d.type == t ? FontWeight.w600 : FontWeight.w400,
          ),
          side: BorderSide(
            color: d.type == t ? NColors.accent : const Color(0xFFD9D9D3),
          ),
          onSelected: (_) => touch('type', () {
            d.type = t;
            // "lent 500 neethu" read as an expense: the person was heard.
            if (t.needsParty && d.partyId == null) {
              d.partyId = d.mentionedPartyId;
            }
          }),
        ),
    ],
  );

  Widget _datePicker() => InkWell(
    borderRadius: BorderRadius.circular(10),
    onTap: () async {
      final picked = await showDatePicker(
        context: context,
        initialDate: d.date,
        firstDate: DateTime(2020),
        lastDate: DateTime(2100),
      );
      if (picked != null) {
        touch('date', () => d.date = dateOnly(picked));
      }
    },
    child: InputDecorator(
      decoration: _deco('Date', 'date'),
      child: Text(dayDate(d.date), style: const TextStyle(fontSize: 15)),
    ),
  );

  Widget _accountPicker(
    String field,
    String label,
    String? value,
    ValueChanged<String?> onChanged,
  ) => _dropdown<String>(field, label, value, {
    for (final a in book.accounts)
      if (!a.archived || a.id == value) a.id: a.name,
  }, onChanged);

  Widget _dropdown<T>(
    String field,
    String label,
    T? value,
    Map<T, String> options,
    ValueChanged<T?> onChanged, {
    bool allowNone = true,
  }) {
    final items = <DropdownMenuItem<T?>>[
      if (allowNone)
        const DropdownMenuItem(
          value: null,
          child: Text('-', style: TextStyle(color: NColors.muted)),
        ),
      for (final e in options.entries)
        DropdownMenuItem(
          value: e.key,
          child: Text(e.value, overflow: TextOverflow.ellipsis),
        ),
    ];
    return DropdownButtonFormField<T?>(
      key: Key(field),
      initialValue: options.containsKey(value) ? value : null,
      isExpanded: true,
      decoration: _deco(label, field),
      items: items,
      onChanged: onChanged,
    );
  }

  /// "Will update: HDFC Bank ₹31,507 → ₹31,267"
  Widget _willUpdate() {
    final v = evaluateArithmetic(amount.text);
    final amt = v == null ? null : rupeesToPaise(v);
    if (amt == null || d.accountId == null) return const SizedBox.shrink();
    final l = widget.state.ledger;
    final lines = <String>[];
    void line(String id, int delta) {
      final a = book.account(id);
      if (a == null) return;
      final now = l.balance(id);
      lines.add(
        a.isCard
            ? '${a.name} owed: ${moneyExact(-now)} → ${moneyExact(-(now + delta))}'
            : '${a.name}: ${moneyExact(now)} → ${moneyExact(now + delta)}',
      );
    }

    final sign = d.type.isInflow ? 1 : -1;
    line(d.accountId!, sign * amt);
    if (d.type == TxnType.transfer && d.toAccountId != null) {
      line(d.toAccountId!, amt);
    }
    final party = book.party(d.partyId);
    if (party != null && d.type.needsParty) {
      lines.add('${party.name}: dues change by ${moneyExact(amt)}');
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'WILL UPDATE',
          style: TextStyle(
            fontSize: 11,
            letterSpacing: 0.4,
            fontWeight: FontWeight.w600,
            color: NColors.muted,
          ),
        ),
        const SizedBox(height: 6),
        for (final s in lines)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(
              children: [
                const Icon(Icons.check, size: 16, color: NColors.accent),
                const SizedBox(width: 8),
                Expanded(child: Text(s, style: const TextStyle(fontSize: 13))),
              ],
            ),
          ),
      ],
    );
  }
}

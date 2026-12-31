import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nectar_core/nectar_core.dart';

import '../platform/bill_text.dart';
import '../platform/gallery.dart';
import '../state/app_state.dart';
import 'attachments.dart';
import 'pages/regular_page.dart';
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
    this.footer,
    this.attachNew = false,
  });

  /// A new entry: bills can be attached before it's saved.
  final bool attachNew;

  /// Extra actions under the form (e.g. "This was for business").
  final Widget? footer;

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
    Widget? footer,
    bool attachNew = false,
  }) {
    final editor = EntryEditor(
      attachNew: attachNew,
      state: state,
      draft: draft,
      onSave: onSave,
      title: title,
      heard: heard,
      onDelete: onDelete,
      saveLabel: saveLabel,
      footer: footer,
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

  /// What to claim back, when not the whole bill (empty: the whole bill).
  late final TextEditingController claimAmount = TextEditingController(
    text: d.claimAmount == null ? '' : amountInput(d.claimAmount!),
  );
  late final Set<String> check = d.toCheck.toSet();
  List<Issue> issues = const [];
  bool saving = false;
  bool saved = false;

  @override
  void initState() {
    super.initState();
    if (widget.attachNew) {
      d.id ??= newId();
      widget.state.addListener(_billsChanged);
      // Bills shared into Nectar are already on it.
      WidgetsBinding.instance.addPostFrameCallback((_) => _billsChanged());
    }
  }

  /// Bills already read, so each is read once.
  final _readBills = <String>{};

  /// What reading the bill filled in, shown under the bills.
  String? billNote;
  bool readingBill = false;

  /// A bill attached to a new entry with no amount yet: read it on this
  /// device and fill in the amount, date and shop, flagged to check.
  Future<void> _billsChanged() async {
    if (!mounted || readingBill || amount.text.trim().isNotEmpty) return;
    final fresh = widget.state.book!
        .filesFor('txn:${d.id}')
        .where((a) => !_readBills.contains(a.id))
        .toList();
    if (fresh.isEmpty) return;
    _readBills.addAll(fresh.map((a) => a.id));
    setState(() => readingBill = true);
    BillGuess? g;
    try {
      for (final a in fresh) {
        final f = await widget.state.files.localFile(a);
        if (f == null) continue;
        g = await readBillFile(
          a.name,
          await f.readAsBytes(),
          today: widget.state.today,
        );
        if (g != null) break;
      }
    } catch (_) {
      // Couldn't read it: the form stays as it was.
    }
    if (!mounted) return;
    setState(() {
      readingBill = false;
      if (g == null) return;
      final filled = <String>[];
      if (g.amount != null && amount.text.trim().isEmpty) {
        amount.text = amountInput(g.amount!);
        d.amount = g.amount;
        check.add('amount');
        filled.add('amount');
      }
      if (g.date != null && d.confidence['date'] != Confidence.high) {
        d.date = dateOnly(g.date!);
        check.add('date');
        filled.add('date');
      }
      if (g.shop != null && description.text.trim().isEmpty) {
        description.text = g.shop!;
        d.description = g.shop!;
        check.add('description');
        filled.add('shop');
      }
      if (filled.isEmpty) return;
      billNote =
          'Read the ${_joinWords(filled)} from the bill. Check '
          '${filled.length == 1 ? 'it' : 'them'} before saving.';
      // The one-line card can't show guesses well: open the full form.
      full = true;
    });
  }

  @override
  void dispose() {
    if (widget.attachNew) widget.state.removeListener(_billsChanged);
    // Closed without saving: bills attached to it go too.
    if (widget.attachNew && !saved && d.id != null) {
      final s = widget.state;
      if (s.book!.txns.every((t) => t.id != d.id)) {
        for (final a in s.book!.filesFor('txn:${d.id}')) {
          s.files.remove(a);
        }
      }
    }
    amount.dispose();
    description.dispose();
    claimAmount.dispose();
    super.dispose();
  }

  /// Typed or spoken and fully understood: one line to check, not a form.
  late bool full =
      !(widget.heard != null &&
          widget.heard!.trim().isNotEmpty &&
          d.isComplete &&
          widget.onDelete == null);

  NectarBook get book => widget.state.book!;

  void touch(String field, VoidCallback change) => setState(() {
    change();
    check.remove(field);
    issues = issues.where((i) => i.field != field).toList();
  });

  /// "Counts as SIP 4th Set": the regular payment this new entry pays.
  Widget _countsAs() {
    final b = widget.state.book!;
    final (t, _) = b.entryFromDraft(d, id: d.id ?? 'draft');
    if (t == null) return const SizedBox.shrink();
    final r = b.recurring.isEmpty ? null : recurringChoice(b, t, d.recurringId);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (r != null) recurringHint(r),
        // A loan payoff is left out of monthly spend: say so where you
        // can change it.
        if (r == null && isLoanPayment(t))
          Padding(padding: const EdgeInsets.only(top: 4), child: _spendRow(t)),
      ],
    );
  }

  /// Counts in monthly spend? Nectar's call until you flip it.
  Widget _spendRow(Txn t) {
    final b = widget.state.book!;
    final def = isLoanPayment(t)
        ? recurringChoice(b, t, d.recurringId) != null
        : true;
    final on = d.inSpend ?? def;
    return spendSwitchRow(
      on: on,
      why: !on && d.inSpend == null
          ? 'Paying off a loan: not this month\'s spending'
          : null,
      onChanged: (v) => setState(() => d.inSpend = v),
    );
  }

  Widget _spendField() {
    final (t, _) = widget.state.book!.entryFromDraft(d, id: d.id ?? 'draft');
    if (t == null || !SpendSwitch.shows(t)) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Align(alignment: Alignment.centerLeft, child: _spendRow(t)),
    );
  }

  /// Phone: take a photo of the bill, attach it, and save.
  Future<void> snapAndSave() async {
    final shot = await ImagePicker().pickImage(
      source: ImageSource.camera,
      requestFullMetadata: false,
    );
    if (shot == null || !mounted) return;
    final bytes = await shot.readAsBytes();
    await widget.state.files.add('txn:${d.id}', shot.name, bytes);
    await keepInGallery(widget.state, bytes);
    await save();
  }

  Future<void> save() async {
    if (saving) return;
    final v = evaluateArithmetic(amount.text);
    d.amount = v == null ? null : rupeesToPaise(v);
    d.description = description.text.trim();
    final c = evaluateArithmetic(claimAmount.text);
    d.claimAmount = c == null ? null : rupeesToPaise(c);
    setState(() => saving = true);
    final result = await widget.onSave(d);
    if (!mounted) return;
    setState(() {
      saving = false;
      issues = result;
    });
    if (result.isEmpty) {
      saved = true;
      Navigator.of(context).pop(true);
    }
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
    // Enter saves, from a field or with nothing focused (⌘Enter too).
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.enter): save,
        const SingleActivator(LogicalKeyboardKey.numpadEnter): save,
        const SingleActivator(LogicalKeyboardKey.enter, meta: true): save,
      },
      child: Focus(
        // Holds the keys when no field is focused; never takes the cursor
        // from the amount field.
        autofocus: !full || d.amount != null,
        child: full
            ? _form(phone, showCategory, showEntity, showParty, showClaim)
            : _quickConfirm(phone),
      ),
    );
  }

  Widget _form(
    bool phone,
    bool showCategory,
    bool showEntity,
    bool showParty,
    bool showClaim,
  ) {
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
                        Icon(Icons.short_text, size: 18, color: NColors.accent),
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
                          onSubmitted: (_) => save(),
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
                  onSubmitted: (_) => save(),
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
                        Text(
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
                                  label: Text(c.stage),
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
                    if (d.claim.isClaimable) ...[
                      const SizedBox(height: 10),
                      TextField(
                        key: const Key('claimAmount'),
                        controller: claimAmount,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: InputDecoration(
                          labelText: 'Amount to claim (₹)',
                          hintText: amount.text.trim().isEmpty
                              ? 'The whole bill'
                              : 'The whole bill: ${amount.text.trim()}',
                          helperText:
                              'Only if it isn\'t the whole bill. Claiming '
                              'less: the rest counts as your own spending.',
                          helperMaxLines: 2,
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                    ],
                  ],
                ],
                if (showParty) ...[
                  const SizedBox(height: 12),
                  // Rebuilt when a new person is added, to show them.
                  KeyedSubtree(
                    key: ValueKey('party-${d.partyId}'),
                    child: _dropdown<String>(
                      'party',
                      'Person or party',
                      d.partyId,
                      {
                        // First, so it isn't lost at the end of a long list.
                        _newParty: '+ New person…',
                        for (final p in book.parties)
                          if (!p.archived || p.id == d.partyId) p.id: p.name,
                      },
                      (v) async {
                        if (v != _newParty) {
                          return touch('party', () => d.partyId = v);
                        }
                        final p = await askNewPerson(
                          context,
                          widget.state,
                          guess: guessPersonName(d.text, book),
                        );
                        if (!mounted) return;
                        // Cancelled: back to who was there.
                        touch('party', () => d.partyId = p?.id ?? d.partyId);
                      },
                    ),
                  ),
                ],
                if (widget.attachNew) _spendField(),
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
                            style: TextStyle(color: NColors.warn, fontSize: 13),
                          ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        if (widget.footer != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
            child: Align(alignment: Alignment.centerLeft, child: widget.footer),
          ),
        if (widget.attachNew)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
            child: Align(
              alignment: Alignment.centerLeft,
              child: FilesStrip(
                key: const Key('newEntryFiles'),
                state: widget.state,
                owner: 'txn:${d.id}',
              ),
            ),
          ),
        if (widget.attachNew && (readingBill || billNote != null))
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
            child: Row(
              children: [
                if (readingBill)
                  const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                else
                  Icon(
                    Icons.document_scanner_outlined,
                    size: 16,
                    color: NColors.warn,
                  ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    readingBill ? 'Reading the bill…' : billNote!,
                    key: const Key('billNote'),
                    style: TextStyle(
                      fontSize: 12,
                      color: readingBill ? NColors.muted : NColors.warn,
                    ),
                  ),
                ),
              ],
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
                  icon: Icon(Icons.delete_outline, color: NColors.danger),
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
                  icon: Icon(
                    Icons.delete_outline,
                    size: 18,
                    color: NColors.danger,
                  ),
                  label: Text(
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
              ] else ...[
                if (widget.attachNew)
                  IconButton(
                    key: const Key('snapAndSaveFull'),
                    tooltip: 'Photo of the bill, then save',
                    onPressed: saving ? null : snapAndSave,
                    icon: const Icon(Icons.photo_camera_outlined),
                  ),
                const SizedBox(width: 8),
              ],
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

  // ------------------------------------------------------ quick confirm

  /// A list to pick one from, for changing a single part.
  Future<T?> _pick<T>(String title, Map<T, String> options) => showDialog<T>(
    context: context,
    builder: (c) => SimpleDialog(
      title: Text(title),
      children: [
        SizedBox(
          width: 340,
          height: options.length > 8 ? 420 : null,
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final e in options.entries)
                ListTile(
                  title: Text(e.value),
                  onTap: () => Navigator.pop(c, e.key),
                ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _part(
    String field,
    String text,
    Future<void> Function() change, {
    IconData? icon,
  }) {
    final flagged = check.contains(field);
    return ActionChip(
      key: Key('part-$field'),
      avatar: icon == null
          ? null
          : Icon(
              icon,
              size: 16,
              color: flagged ? NColors.warn : NColors.accent,
            ),
      label: Text(text),
      backgroundColor: flagged ? NColors.warnTint : NColors.surface,
      side: BorderSide(color: flagged ? NColors.warnBorder : NColors.border),
      onPressed: change,
    );
  }

  Widget _quickConfirm(bool phone) {
    String? name(String? id) => id == null ? null : book.account(id)?.name;
    final party = book.parties.where((p) => p.id == d.partyId).firstOrNull;
    final showCategory = !{
      TxnType.transfer,
      TxnType.gotBack,
      TxnType.borrowed,
    }.contains(d.type);
    final showClaim =
        d.type == TxnType.expense &&
        d.entity != null &&
        normalizeName(d.entity!) != 'personal';
    final parts = <Widget>[
      _part('type', d.type.label, () async {
        final t = await _pick('Type', {
          for (final t in TxnType.values) t: t.label,
        });
        if (t != null) touch('type', () => d.type = t);
      }),
      if (showCategory && d.category != null)
        _part('category', d.category!, icon: Icons.label_outline, () async {
          final c = await _pick('Category', {
            for (final c in book.categories) c.name: c.name,
          });
          if (c != null) touch('category', () => d.category = c);
        }),
      _part(
        'account',
        d.type == TxnType.transfer
            ? '${name(d.accountId) ?? '?'} → ${name(d.toAccountId) ?? '?'}'
            : name(d.accountId) ?? 'Account?',
        icon: Icons.account_balance_wallet_outlined,
        () async {
          final a = await _pick('Account', {
            for (final a in book.accounts.where((a) => !a.archived))
              a.id: a.name,
          });
          if (a != null) touch('account', () => d.accountId = a);
        },
      ),
      if (d.type != TxnType.transfer && d.entity != null)
        _part('entity', d.entity!, icon: Icons.business_outlined, () async {
          final e = await _pick('Company', {
            for (final e in book.entitiesOn(d.date)) e: e,
          });
          if (e != null) touch('entity', () => d.entity = e);
        }),
      if (party != null)
        _part('party', party.name, icon: Icons.person_outline, () async {
          setState(() => full = true);
        }),
      _part('date', dayDate(d.date), icon: Icons.event_outlined, () async {
        final picked = await showDatePicker(
          context: context,
          initialDate: d.date,
          firstDate: DateTime(2020),
          lastDate: DateTime(2100),
        );
        if (picked != null) touch('date', () => d.date = dateOnly(picked));
      }),
      if (showClaim)
        _part('claim', 'Claim: ${d.claim.stage}', icon: Icons.replay, () async {
          final c = await _pick('Claim back', {
            for (final c in Claim.values) c: c.stage,
          });
          if (c != null) touch('claim', () => d.claim = c);
        }),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '“${widget.heard!.trim()}”',
                  style: TextStyle(fontSize: 13, color: NColors.muted),
                ),
              ),
              IconButton(
                tooltip: 'Close',
                onPressed: () => Navigator.of(context).pop(false),
                icon: const Icon(Icons.close, size: 20),
              ),
            ],
          ),
          const SizedBox(height: 4),
          InkWell(
            key: const Key('quickAmount'),
            onTap: () => setState(() => full = true),
            child: Text(
              moneyExact(d.amount!),
              style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w700),
            ),
          ),
          if (d.description.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(d.description, style: const TextStyle(fontSize: 15)),
            ),
          const SizedBox(height: 14),
          Wrap(spacing: 8, runSpacing: 8, children: parts),
          if (check.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              'Amber parts are guesses: tap to change, or save if they\'re right.',
              style: TextStyle(fontSize: 12, color: NColors.warn),
            ),
          ],
          for (final i in issues)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                i.message,
                style: TextStyle(color: NColors.warn, fontSize: 13),
              ),
            ),
          if (widget.attachNew) _countsAs(),
          if (widget.attachNew &&
              widget.state.book!.filesFor('txn:${d.id}').isNotEmpty) ...[
            const SizedBox(height: 12),
            FilesStrip(state: widget.state, owner: 'txn:${d.id}'),
          ],
          const SizedBox(height: 18),
          Row(
            children: [
              TextButton(
                key: const Key('moreDetails'),
                onPressed: () => setState(() => full = true),
                child: const Text('More details'),
              ),
              if (widget.attachNew && phone)
                IconButton(
                  key: const Key('snapAndSave'),
                  tooltip: 'Photo of the bill, then save',
                  onPressed: saving ? null : snapAndSave,
                  icon: const Icon(Icons.photo_camera_outlined),
                ),
              const SizedBox(width: 12),
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton(
                    key: const Key('save'),
                    style: FilledButton.styleFrom(
                      minimumSize: Size(phone ? 160 : 120, phone ? 48 : 40),
                    ),
                    onPressed: saving ? null : save,
                    child: Text(widget.saveLabel),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------ pieces

  InputDecoration _deco(String label, String field, {String? hint}) {
    final flagged =
        check.contains(field) || issues.any((i) => i.field == field);
    return InputDecoration(
      labelText: label,
      hintText: hint,
      helperText: !flagged
          ? null
          : field == 'description' && d.spellingFixed.isNotEmpty
          ? 'Spelling corrected: ${d.spellingFixed.join(', ')}. Check this'
          : 'Check this',
      helperStyle: TextStyle(color: NColors.warn, fontSize: 11),
      enabledBorder: flagged
          ? OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide(color: NColors.highlight, width: 1.5),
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
            color: d.type == t ? NColors.accent : NColors.fieldBorder,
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
        DropdownMenuItem(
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
        Text(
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
                Icon(Icons.check, size: 16, color: NColors.accent),
                const SizedBox(width: 8),
                Expanded(child: Text(s, style: const TextStyle(fontSize: 13))),
              ],
            ),
          ),
      ],
    );
  }
}

const _newParty = '__new_party__';

/// A name after "to", "from" or "with" in what you typed ("lent 500 to
/// Ravi Kumar" → "Ravi Kumar"), when it isn't a known person or account.
String? guessPersonName(String text, NectarBook book) {
  final m = RegExp(
    r'\b(?:to|from|with|by)\s+([A-Za-z][A-Za-z.]*(?:\s+[A-Za-z][A-Za-z.]*)?)',
    caseSensitive: false,
  ).allMatches(text).lastOrNull;
  if (m == null) return null;
  final words = m.group(1)!.split(RegExp(r'\s+'));
  const skip = {
    'my',
    'the',
    'a',
    'an',
    'cash',
    'bank',
    'card',
    'for',
    'on',
    'from',
    'to',
    'with',
    'via',
    'using',
    'by',
    'in',
    'at',
    'and',
    'today',
  };
  final kept = <String>[];
  for (final w in words) {
    if (skip.contains(w.toLowerCase())) break;
    kept.add(w);
  }
  if (kept.isEmpty) return null;
  final name = kept.map((w) => w[0].toUpperCase() + w.substring(1)).join(' ');
  final n = normalizeName(name);
  bool known(String x) {
    final k = normalizeName(x);
    return k == n || k.startsWith('$n ') || n.startsWith('$k ');
  }

  if (book.parties.any((p) => known(p.name))) return null;
  if (book.accounts.any((a) => known(a.name))) return null;
  return name;
}

/// Adds a person without leaving the entry. Returns them, or null.
Future<Party?> askNewPerson(
  BuildContext context,
  AppState state, {
  String? guess,
}) async {
  final name = TextEditingController(text: guess ?? '');
  String? error;
  final made = await showDialog<String>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) {
        void done() {
          final n = name.text.trim();
          if (n.isEmpty) return set(() => error = 'Type their name.');
          final clash = state.book!.parties.where(
            (p) => normalizeName(p.name) == normalizeName(n),
          );
          if (clash.isNotEmpty) {
            return set(() => error = '${clash.first.name} is already there.');
          }
          Navigator.of(c).pop(n);
        }

        return AlertDialog(
          key: const Key('newPerson'),
          title: const Text('New person'),
          content: TextField(
            key: const Key('newPersonName'),
            controller: name,
            autofocus: true,
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(labelText: 'Name', errorText: error),
            onSubmitted: (_) => done(),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(c).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              key: const Key('addPerson'),
              onPressed: done,
              child: const Text('Add'),
            ),
          ],
        );
      },
    ),
  );
  if (made == null) return null;
  return state.saveParty(Party(id: '', name: made), isNew: true);
}

/// "amount, date and shop".
String _joinWords(List<String> w) => w.length <= 1
    ? w.join()
    : '${w.take(w.length - 1).join(', ')} and ${w.last}';

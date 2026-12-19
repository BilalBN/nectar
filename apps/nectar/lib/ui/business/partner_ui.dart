// Companies that bill clients for you (Antcep): their terms, money they
// pass on to you, and the account statement to send them.
import 'dart:io';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nectar_core/nectar_core.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

import '../../state/app_state.dart';
import '../form_sheet.dart';
import '../format.dart';
import '../widgets.dart';
import 'common.dart';
import 'forms.dart';
import '../info.dart';

// ------------------------------------------------------------ release

/// "Money from Antcep": tags an incoming ledger entry as money a billing
/// partner passed on, and works out the TDS they cut.
Future<void> showReleaseEditor(
  BuildContext context,
  AppState s,
  Txn t, {
  String? company,
}) => showFormSheet(context, _Release(s, t, company));

class _Release extends StatefulWidget {
  const _Release(this.state, this.t, this.company);
  final AppState state;
  final Txn t;
  final String? company;
  @override
  State<_Release> createState() => _ReleaseState();
}

enum _What { share, gst, tds }

class _ReleaseState extends State<_Release> {
  late final tag = widget.t.business?.kind == BizTagKind.release
      ? widget.t.business
      : null;
  late String? company =
      tag?.company ??
      widget.company ??
      widget.state.bizBook.partners.values.firstOrNull?.company;
  late String? projectId = tag?.projectId;
  late _What what = switch (tag?.milestone) {
    'GST credit' => _What.gst,
    'TDS passed back' => _What.tds,
    _ => _What.share,
  };
  late final tds = TextEditingController(
    text: pctInput(
      tag?.tdsPct ??
          widget.state.bizBook.partnerFor(company)?.payoutTdsPct ??
          0.1,
    ),
  );

  double get _tds => what == _What.share ? (readPct(tds.text) ?? 0) : 0;
  Paise get gross => _tds <= 0 || _tds >= 1
      ? widget.t.amount
      : roundRupee(widget.t.amount / (1 - _tds));

  Future<void> save() async {
    if (company == null) return;
    await widget.state.tagTxn(
      widget.t.id,
      BizTag(
        kind: BizTagKind.release,
        company: company,
        projectId: projectId,
        tdsPct: _tds,
        milestone: switch (what) {
          _What.share => null,
          _What.gst => 'GST credit',
          _What.tds => 'TDS passed back',
        },
      ),
    );
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.state.bizBook;
    final partners = b.partners.values.map((p) => p.company).toList();
    final projects = [
      for (final p in b.projects)
        if (company == null ||
            normalizeName(p.company ?? '') == normalizeName(company!))
          p,
    ];
    return FormSheet(
      onSubmit: () => company == null ? null : save(),
      title: 'Money from ${company ?? 'a billing partner'}',
      fields: [
        Text(
          '${fullDate(widget.t.date)} · ${moneyExact(widget.t.amount)} into '
          '${widget.state.book!.account(widget.t.accountId)?.name ?? ''}',
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 12),
        if (partners.isEmpty)
          muted(
            'Set which companies bill clients for you first: Business → '
            'GST and TDS → Companies that bill clients for you.',
          )
        else ...[
          LabeledPicker<String?>(
            label: 'From',
            value: company,
            items: {for (final c in partners) c: c},
            onChanged: (v) => setState(() {
              company = v;
              tds.text = pctInput(b.partnerFor(v)?.payoutTdsPct ?? 0.1);
            }),
          ),
          LabeledPicker<String?>(
            label: 'For project',
            value: projectId,
            items: {
              null: 'Several, or not sure',
              for (final p in projects) p.id: '${p.code} · ${p.name}',
            },
            onChanged: (v) => setState(() => projectId = v),
          ),
          LabeledPicker<_What>(
            label: 'What it is',
            value: what,
            items: const {
              _What.share: 'Your share of the project money',
              _What.gst: 'GST credit they released',
              _What.tds: 'TDS they got back and passed on',
            },
            onChanged: (v) => setState(() => what = v),
          ),
          if (what == _What.share) ...[
            LabeledField(
              label: 'TDS they cut (%)',
              controller: tds,
              number: true,
            ),
            ListenableBuilder(
              listenable: tds,
              builder: (_, _) => Preview([
                ('They paid out', moneyExact(gross)),
                (
                  'TDS cut, comes back when you file',
                  moneyExact(gross - widget.t.amount),
                ),
                ('Reached you', moneyExact(widget.t.amount)),
              ]),
            ),
          ],
        ],
      ],
      actions: [
        if (tag != null)
          TextButton(
            onPressed: () async {
              await widget.state.untagTxn(widget.t.id);
              if (context.mounted) Navigator.of(context).pop();
            },
            child: const Text('Not from them'),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('releaseSave'),
          onPressed: company == null ? null : save,
          child: const Text('Save'),
        ),
      ],
    );
  }
}

// -------------------------------------------------------------- terms

/// Business → GST and TDS: which companies bill clients for you.
class PartnerTermsPanel extends StatelessWidget {
  const PartnerTermsPanel({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final s = state;
    final b = s.book!.business;
    final companies = s.bizCompanies
        .where((c) => normalizeName(c) != 'personal')
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle(
          'Companies that bill clients for you',
          info:
              'Tick a company that sends the invoice to the client in its own '
              'name, collects the money, and then passes your share on to '
              'you after its fee and the TDS it cuts (for example Antcep). '
              'Nectar then tracks what it has collected, what it still owes '
              'you, and makes the account statement to send it. Set its fee '
              'on each project. Leave a company unticked if you invoice '
              'clients yourself under it.',
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final c in companies)
              FilterChip(
                key: Key('partner-$c'),
                label: Text(c),
                selected: b.partnerFor(c) != null,
                onSelected: (on) =>
                    s.setPartner(c, on ? PartnerTerms(company: c) : null),
              ),
          ],
        ),
        for (final t in b.partners.values)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 6,
              children: [
                Text(
                  t.company,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                DropdownButton<double>(
                  value: const [0.0, 0.01, 0.02, 0.1].contains(t.payoutTdsPct)
                      ? t.payoutTdsPct
                      : 0.1,
                  items: const [
                    DropdownMenuItem(value: 0.1, child: Text('Cuts 10% TDS')),
                    DropdownMenuItem(value: 0.02, child: Text('Cuts 2% TDS')),
                    DropdownMenuItem(value: 0.01, child: Text('Cuts 1% TDS')),
                    DropdownMenuItem(value: 0.0, child: Text('No TDS')),
                  ],
                  onChanged: (v) => s.setPartner(
                    t.company,
                    PartnerTerms(
                      company: t.company,
                      payoutTdsPct: v ?? 0.1,
                      holdsGst: t.holdsGst,
                    ),
                  ),
                ),
                FilterChip(
                  label: const Text('Holds GST credit until their return'),
                  selected: t.holdsGst,
                  onSelected: (v) => s.setPartner(
                    t.company,
                    PartnerTerms(
                      company: t.company,
                      payoutTdsPct: t.payoutTdsPct,
                      holdsGst: v,
                    ),
                  ),
                ),
                TextButton.icon(
                  key: Key('statement-${t.company}'),
                  onPressed: () => showPartnerStatement(context, s, t.company),
                  icon: const Icon(Icons.description_outlined, size: 16),
                  label: const Text('Account statement'),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

// ---------------------------------------------------------- statement

Future<void> showPartnerStatement(
  BuildContext context,
  AppState s,
  String company,
) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (_) => _StatementPage(state: s, company: company),
  ),
);

class _StatementPage extends StatelessWidget {
  const _StatementPage({required this.state, required this.company});
  final AppState state;
  final String company;

  @override
  Widget build(BuildContext context) {
    final st = partnerStatement(state.book!, company);
    final narrow = isNarrow(context);
    Widget sum(
      String label,
      Paise v, {
      String? info,
      bool strong = false,
      bool minus = false,
    }) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Row(
              children: [
                Flexible(
                  child: Text(
                    label,
                    style: TextStyle(
                      fontWeight: strong ? FontWeight.w700 : FontWeight.w400,
                    ),
                  ),
                ),
                if (info != null) ...[const SizedBox(width: 4), InfoDot(info)],
              ],
            ),
          ),
          Text(
            '${minus && v != 0 ? '- ' : ''}${moneyExact(v)}',
            style: TextStyle(
              fontWeight: strong ? FontWeight.w700 : FontWeight.w500,
              fontSize: strong ? 16 : 14,
            ),
          ),
        ],
      ),
    );
    return Scaffold(
      appBar: AppBar(
        title: Text('Statement with $company'),
        actions: [
          TextButton.icon(
            key: const Key('statementPdf'),
            onPressed: () => _export(context, st, pdf: true),
            icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
            label: const Text('PDF'),
          ),
          TextButton.icon(
            key: const Key('statementExcel'),
            onPressed: () => _export(context, st, pdf: false),
            icon: const Icon(Icons.grid_on, size: 18),
            label: const Text('Excel'),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: ListView(
        padding: EdgeInsets.all(narrow ? 16 : 24),
        children: [
          TwoUp(
            sameHeight: true,
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SectionTitle('What they hold for you'),
                  sum(
                    'Clients paid into ${st.accounts.map((a) => a.name).join(', ')}',
                    st.received,
                  ),
                  if (st.putIn > 0) sum('You paid in', st.putIn),
                  sum('Paid to vendors', st.paidVendors, minus: true),
                  sum(
                    'Vendor TDS they deposit',
                    st.vendorTds,
                    minus: true,
                    info: 'TDS held back from vendors. It\'s the government\'s; they deposit it by the 7th of the next month.',
                  ),
                  sum(
                    'GST they pay',
                    st.gstToPay,
                    minus: true,
                    info:
                        'GST on your invoices (${moneyExact(st.gstCollected)}) less the GST credit on vendor bills (${moneyExact(st.vendorGst)}).',
                  ),
                  if (st.expenses > 0)
                    sum('Expenses they paid', st.expenses, minus: true),
                  if (st.feeSoFar > 0)
                    sum(
                      'Their fee so far',
                      st.feeSoFar,
                      minus: true,
                      info:
                          'The agreed fee (${moneyExact(st.feeAgreed)} in all) for the share of each project collected so far.',
                    ),
                  if (st.released > 0) ...[
                    sum('Paid to you', st.released, minus: true),
                    sum(
                      'TDS they cut paying you',
                      st.releasedTds,
                      minus: true,
                      info: 'Comes back to you when you file your return.',
                    ),
                  ],
                  const Divider(height: 20),
                  sum('Held for you', st.balance, strong: true),
                  if (st.terms.holdsGst && st.vendorGst > 0)
                    sum(
                      'Of which GST credit, after their return',
                      st.vendorGst,
                    ),
                  sum('Can be paid to you now', st.availableNow, strong: true),
                ],
              ),
            ),
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SectionTitle('On its way later'),
                  sum(
                    'TDS the client cut, under their PAN',
                    st.clientTds,
                    info:
                        '$company claims it when it files, then passes it on to you.',
                  ),
                  if (st.terms.holdsGst)
                    sum(
                      'GST credit on vendor bills',
                      st.vendorGst,
                      info: 'Released once $company\'s GST return settles.',
                    ),
                  if (st.releasedTds > 0)
                    sum(
                      'TDS cut when paying you',
                      st.releasedTds,
                      info: 'Shows in your Form 26AS; you get it back when you file.',
                    ),
                  const SizedBox(height: 12),
                  const SectionTitle('Their fee, by project'),
                  for (final p in st.projects.where(
                    (p) => p.figures.expected > 0 || p.fee > 0,
                  ))
                    sum(
                      '${p.figures.project.code} · collected ${money(p.figures.received)} of ${money(p.figures.expected)}',
                      p.fee,
                      info: p.fee == 0
                          ? 'No fee on this project.'
                          : 'Their fee: ${p.figures.project.fee.label} = ${moneyExact(p.fee)}; ${moneyExact(p.feeSoFar)} so far.',
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          const SectionTitle('Every movement'),
          Panel(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: BizTable(
              columns: const [
                'Date',
                'Project',
                'What',
                'In',
                'Out',
                'TDS',
                'GST',
              ],
              numeric: const {3, 4, 5, 6},
              flex: const [2, 2, 6, 3, 3, 2, 2],
              rows: [
                for (final l in st.lines)
                  [
                    Text(shortDate(l.date)),
                    Text(l.project ?? '-'),
                    Text(l.what, overflow: TextOverflow.ellipsis),
                    l.moneyIn == 0 ? const Text('') : MoneyText(l.moneyIn),
                    l.moneyOut == 0 ? const Text('') : MoneyText(l.moneyOut),
                    l.tds == 0 ? const Text('') : MoneyText(l.tds),
                    l.gst == 0 ? const Text('') : MoneyText(l.gst),
                  ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

String _rs(Paise p) => 'Rs ${formatInr(p, symbol: false)}';

Future<Uint8List> buildStatementPdf(PartnerStatement st, DateTime made) async {
  final doc = pw.Document(
    title: 'Statement with ${st.company}',
    creator: 'Nectar',
  );
  const muted = PdfColor.fromInt(0xFF5B616E);
  const blue = PdfColor.fromInt(0xFF1E3A8A);
  pw.Widget row(
    String a,
    Paise v, {
    bool strong = false,
    bool minus = false,
  }) => pw.Padding(
    padding: const pw.EdgeInsets.symmetric(vertical: 2),
    child: pw.Row(
      children: [
        pw.Expanded(
          child: pw.Text(
            a,
            style: pw.TextStyle(fontWeight: strong ? pw.FontWeight.bold : null),
          ),
        ),
        pw.Text(
          '${minus && v != 0 ? '- ' : ''}${_rs(v)}',
          style: pw.TextStyle(fontWeight: strong ? pw.FontWeight.bold : null),
        ),
      ],
    ),
  );
  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(36),
      footer: (ctx) => pw.Align(
        alignment: pw.Alignment.centerRight,
        child: pw.Text(
          'Page ${ctx.pageNumber} of ${ctx.pagesCount}',
          style: const pw.TextStyle(color: muted, fontSize: 9),
        ),
      ),
      build: (ctx) => [
        pw.Text(
          'Account statement with ${st.company}',
          style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold),
        ),
        pw.SizedBox(height: 4),
        pw.Text(
          'As of ${fullDate(made)} · accounts: ${st.accounts.map((a) => a.name).join(', ')}',
          style: const pw.TextStyle(color: muted),
        ),
        pw.SizedBox(height: 14),
        pw.Text(
          'Summary',
          style: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: blue),
        ),
        pw.SizedBox(height: 4),
        row('Received from clients (after their TDS)', st.received),
        if (st.putIn > 0) row('Paid in by us', st.putIn),
        row('Paid to vendors', st.paidVendors, minus: true),
        row('Vendor TDS to deposit', st.vendorTds, minus: true),
        row(
          'GST payable (collected ${_rs(st.gstCollected)} less credit ${_rs(st.vendorGst)})',
          st.gstToPay,
          minus: true,
        ),
        if (st.expenses > 0) row('Expenses paid', st.expenses, minus: true),
        if (st.feeSoFar > 0)
          row('Fee on collections so far', st.feeSoFar, minus: true),
        if (st.released > 0) row('Paid to us', st.released, minus: true),
        if (st.releasedTds > 0)
          row('TDS deducted on payments to us', st.releasedTds, minus: true),
        pw.Divider(),
        row('Balance held for us', st.balance, strong: true),
        if (st.terms.holdsGst && st.vendorGst > 0)
          row('Of which GST credit, after the GST return', st.vendorGst),
        row('Can be paid now', st.availableNow, strong: true),
        pw.SizedBox(height: 8),
        row(
          'TDS deducted by clients (under ${st.company}\'s PAN), to pass on after filing',
          st.clientTds,
        ),
        pw.SizedBox(height: 16),
        pw.Text(
          'Projects',
          style: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: blue),
        ),
        pw.SizedBox(height: 4),
        pw.TableHelper.fromTextArray(
          headers: [
            'Project',
            'Price',
            'Collected',
            'Fee agreed',
            'Fee so far',
          ],
          data: [
            for (final p in st.projects.where(
              (p) => p.figures.expected > 0 || p.fee > 0,
            ))
              [
                '${p.figures.project.code} ${p.figures.project.name}',
                _rs(p.figures.selling),
                _rs(p.figures.received),
                _rs(p.fee),
                _rs(p.feeSoFar),
              ],
          ],
          headerStyle: pw.TextStyle(
            fontWeight: pw.FontWeight.bold,
            fontSize: 9,
          ),
          cellStyle: const pw.TextStyle(fontSize: 9),
          cellAlignments: {
            for (var i = 1; i < 5; i++) i: pw.Alignment.centerRight,
          },
        ),
        pw.SizedBox(height: 16),
        pw.Text(
          'Every movement',
          style: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: blue),
        ),
        pw.SizedBox(height: 4),
        pw.Text(
          'Amounts in rupees.',
          style: const pw.TextStyle(color: muted, fontSize: 8),
        ),
        pw.SizedBox(height: 4),
        pw.TableHelper.fromTextArray(
          headers: ['Date', 'Project', 'What', 'In', 'Out', 'TDS', 'GST'],
          columnWidths: {
            0: const pw.FlexColumnWidth(2.1),
            1: const pw.FlexColumnWidth(1.4),
            2: const pw.FlexColumnWidth(6),
            3: const pw.FlexColumnWidth(1.6),
            4: const pw.FlexColumnWidth(1.6),
            5: const pw.FlexColumnWidth(1.3),
            6: const pw.FlexColumnWidth(1.3),
          },
          data: [
            for (final l in st.lines)
              [
                fullDate(l.date),
                l.project ?? '',
                l.what,
                l.moneyIn == 0 ? '' : formatInr(l.moneyIn, symbol: false),
                l.moneyOut == 0 ? '' : formatInr(l.moneyOut, symbol: false),
                l.tds == 0 ? '' : formatInr(l.tds, symbol: false),
                l.gst == 0 ? '' : formatInr(l.gst, symbol: false),
              ],
          ],
          headerStyle: pw.TextStyle(
            fontWeight: pw.FontWeight.bold,
            fontSize: 8,
          ),
          cellStyle: const pw.TextStyle(fontSize: 8),
          cellAlignments: {
            for (var i = 3; i < 7; i++) i: pw.Alignment.centerRight,
          },
        ),
      ],
    ),
  );
  return doc.save();
}

/// The statement as a workbook: Summary, Projects and Movements tabs.
List<int> buildStatementXlsx(PartnerStatement st, DateTime made) {
  num rs(Paise p) => p / 100;
  return encodeXlsx({
    'Summary': [
      ['Account statement with ${st.company}'],
      ['As of', made],
      [],
      ['Received from clients (after their TDS)', rs(st.received)],
      ['Paid in by us', rs(st.putIn)],
      ['Paid to vendors', -rs(st.paidVendors)],
      ['Vendor TDS to deposit', -rs(st.vendorTds)],
      ['GST collected', rs(st.gstCollected)],
      ['GST credit on vendor bills', rs(st.vendorGst)],
      ['GST payable', -rs(st.gstToPay)],
      ['Expenses paid', -rs(st.expenses)],
      ['Fee on collections so far', -rs(st.feeSoFar)],
      ['Paid to us', -rs(st.released)],
      ['TDS deducted on payments to us', -rs(st.releasedTds)],
      ['Balance held for us', rs(st.balance)],
      ['Can be paid now', rs(st.availableNow)],
      ['TDS deducted by clients, to pass on after filing', rs(st.clientTds)],
    ],
    'Projects': [
      [
        'Project',
        'Name',
        'Price',
        'Client pays',
        'Collected',
        'Fee agreed',
        'Fee so far',
      ],
      for (final p in st.projects)
        [
          p.figures.project.code,
          p.figures.project.name,
          rs(p.figures.selling),
          rs(p.figures.expected),
          rs(p.figures.received),
          rs(p.fee),
          rs(p.feeSoFar),
        ],
    ],
    'Movements': [
      ['Date', 'Project', 'What', 'In', 'Out', 'TDS', 'GST'],
      for (final l in st.lines)
        [
          l.date,
          l.project ?? '',
          l.what,
          rs(l.moneyIn),
          rs(l.moneyOut),
          rs(l.tds),
          rs(l.gst),
        ],
    ],
  });
}

Future<void> _export(
  BuildContext context,
  PartnerStatement st, {
  required bool pdf,
}) async {
  final made = DateTime.now();
  String two(int n) => n.toString().padLeft(2, '0');
  final name =
      '${st.company}-statement-${made.year}-${two(made.month)}-${two(made.day)}.${pdf ? 'pdf' : 'xlsx'}';
  final bytes = pdf
      ? await buildStatementPdf(st, made)
      : buildStatementXlsx(st, made);
  final mime = pdf
      ? 'application/pdf'
      : 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
  if (Platform.isMacOS || Platform.isWindows || Platform.isLinux) {
    final where = await getSaveLocation(
      suggestedName: name,
      acceptedTypeGroups: [
        XTypeGroup(
          label: pdf ? 'PDF' : 'Excel',
          extensions: [pdf ? 'pdf' : 'xlsx'],
        ),
      ],
    );
    if (where == null) return;
    await File(where.path).writeAsBytes(bytes);
    if (context.mounted) showMessage(context, 'Saved $name');
    return;
  }
  final dir = await getTemporaryDirectory();
  final f = File('${dir.path}/$name');
  await f.writeAsBytes(bytes);
  await SharePlus.instance.share(
    ShareParams(
      files: [XFile(f.path, mimeType: mime)],
      subject: name,
    ),
  );
}

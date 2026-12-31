import 'dart:io';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nectar_core/nectar_core.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

import 'claim_bills.dart';

import '../state/app_state.dart';
import '../ui/format.dart';
import '../ui/gather_bills.dart';
import '../ui/widgets.dart';

/// "Rs 1,234.50": the PDF's built-in font has no rupee sign.
String _rs(Paise p) => 'Rs ${formatInr(p, symbol: false)}';

/// Builds the claims PDF on this device.
Future<Uint8List> buildClaimsPdf({
  required List<CompanyClaims> groups,
  required String title,
  required String period,
  required DateTime made,
  List<ClaimBill> bills = const [],
}) async {
  final doc = pw.Document(title: title, creator: 'Nectar');
  // Which bills belong to each entry, for the table's "Bills" column.
  final billNos = <String, List<int>>{};
  for (final b in bills) {
    billNos.putIfAbsent(b.entry.txn.id, () => []).add(b.no);
  }
  final withBills = bills.isNotEmpty;
  const green = PdfColor.fromInt(0xFF0B7A63);
  const muted = PdfColor.fromInt(0xFF5B616E);
  final grand = groups.fold<Paise>(0, (t, g) => t + g.outstanding);

  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(36),
      header: (ctx) => ctx.pageNumber == 1
          ? pw.SizedBox()
          : pw.Text(
              title,
              style: const pw.TextStyle(color: muted, fontSize: 9),
            ),
      footer: (ctx) => pw.Align(
        alignment: pw.Alignment.centerRight,
        child: pw.Text(
          'Page ${ctx.pageNumber} of ${ctx.pagesCount}',
          style: const pw.TextStyle(color: muted, fontSize: 9),
        ),
      ),
      build: (ctx) => [
        pw.Text(
          title,
          style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold),
        ),
        pw.SizedBox(height: 4),
        pw.Text(
          '$period · made ${fullDate(made)}',
          style: const pw.TextStyle(color: muted),
        ),
        pw.SizedBox(height: 4),
        pw.Text(
          'To come back: ${_rs(grand)}',
          style: pw.TextStyle(color: green, fontWeight: pw.FontWeight.bold),
        ),
        for (final g in groups) ...[
          pw.SizedBox(height: 18),
          pw.Text(
            g.heading,
            style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold),
          ),
          pw.Text(
            [
              'To claim ${_rs(g.toClaim)}',
              'Claimed ${_rs(g.claimed)}',
              if (g.received > 0) 'Received ${_rs(g.received)}',
            ].join('   '),
            style: const pw.TextStyle(color: muted, fontSize: 10),
          ),
          pw.SizedBox(height: 6),
          pw.TableHelper.fromTextArray(
            headers: [
              'Date',
              'Description',
              'Company',
              'Stage',
              'Amount',
              if (withBills) 'Bills',
            ],
            data: [
              for (final e in g.entries)
                [
                  fullDate(e.txn.date),
                  e.txn.description,
                  e.company,
                  e.txn.claim.stage,
                  _rs(e.txn.toClaimBack),
                  if (withBills)
                    (billNos[e.txn.id] ?? const []).map((n) => '#$n').join(' '),
                ],
            ],
            headerStyle: pw.TextStyle(
              fontWeight: pw.FontWeight.bold,
              fontSize: 9,
            ),
            cellStyle: const pw.TextStyle(fontSize: 9),
            headerDecoration: const pw.BoxDecoration(
              color: PdfColor.fromInt(0xFFE3F2EE),
            ),
            cellAlignments: {4: pw.Alignment.centerRight},
            columnWidths: {
              0: const pw.FixedColumnWidth(62),
              1: const pw.FlexColumnWidth(),
              2: const pw.FixedColumnWidth(60),
              3: const pw.FixedColumnWidth(52),
              4: const pw.FixedColumnWidth(72),
              if (withBills) 5: const pw.FixedColumnWidth(40),
            },
          ),
          pw.SizedBox(height: 4),
          pw.Align(
            alignment: pw.Alignment.centerRight,
            child: pw.Text(
              'Total ${_rs(g.entries.fold(0, (t, e) => t + e.txn.toClaimBack))}',
              style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
            ),
          ),
        ],
      ],
    ),
  );
  // The bills: each picture on its own page, captioned to match its line.
  for (final b in bills) {
    final caption =
        'Bill #${b.no} · ${fullDate(b.entry.txn.date)} · '
        '${b.entry.txn.description} · ${b.entry.company} · '
        '${_rs(b.entry.txn.toClaimBack)}';
    if (b.pages.isEmpty) continue;
    for (final (i, page) in b.pages.indexed) {
      doc.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.all(28),
          build: (_) => pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                caption,
                style: pw.TextStyle(
                  fontSize: 10,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              pw.Text(
                b.pages.length > 1
                    ? '${b.name} · page ${i + 1} of ${b.pages.length}'
                    : b.name,
                style: const pw.TextStyle(fontSize: 8, color: muted),
              ),
              pw.SizedBox(height: 8),
              pw.Expanded(
                child: pw.Center(
                  child: pw.Image(pw.MemoryImage(page), fit: pw.BoxFit.contain),
                ),
              ),
            ],
          ),
        ),
      );
    }
  }
  // Bills that couldn't go in, and why.
  final left = bills.where((b) => b.pages.isEmpty).toList();
  if (left.isNotEmpty) {
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(36),
        build: (_) => [
          pw.Text(
            'Bills not shown in this report',
            style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 8),
          for (final b in left)
            pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 6),
              child: pw.Text(
                '#${b.no}  ${b.name} (${fullDate(b.entry.txn.date)}, '
                '${b.entry.txn.description}, ${_rs(b.entry.txn.toClaimBack)}): '
                '${b.note ?? ''}',
                style: const pw.TextStyle(fontSize: 10),
              ),
            ),
        ],
      ),
    );
  }
  return doc.save();
}

/// Makes the PDF and saves it (Mac) or opens the share sheet (phone).
Future<void> exportClaimsPdf(
  BuildContext context, {
  required List<CompanyClaims> groups,
  required String title,
  required String period,
  AppState? state,
}) async {
  final made = DateTime.now();
  final count = state == null
      ? 0
      : [
          for (final g in groups)
            for (final e in g.entries)
              ...state.book!.filesFor('txn:${e.txn.id}'),
        ].length;
  var bills = const <ClaimBill>[];
  if (count > 0) {
    final pick = await _askBills(context, count);
    if (pick == null || !context.mounted) return;
    if (pick.include) {
      // Every bill must be in the report: fetch any that aren't here yet.
      if (!await gatherBills(context, state!, groups) || !context.mounted) {
        return;
      }
      showMessage(context, 'Adding $count ${count == 1 ? 'bill' : 'bills'}…');
      bills = await billsFor(state, groups, highQuality: pick.hq);
    }
  }
  final bytes = await buildClaimsPdf(
    groups: groups,
    title: title,
    period: period,
    made: made,
    bills: bills,
  );
  final name =
      '${title.replaceAll(' ', '-')}-${made.year}-${made.month.toString().padLeft(2, '0')}-${made.day.toString().padLeft(2, '0')}.pdf';
  if (Platform.isMacOS || Platform.isWindows || Platform.isLinux) {
    final where = await getSaveLocation(
      suggestedName: name,
      acceptedTypeGroups: const [
        XTypeGroup(label: 'PDF', extensions: ['pdf']),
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
    ShareParams(files: [XFile(f.path, mimeType: 'application/pdf')]),
  );
}

Future<({bool include, bool hq})?> _askBills(BuildContext context, int n) {
  var include = true;
  var hq = false;
  return showDialog<({bool include, bool hq})>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AlertDialog(
        title: const Text('Claims PDF'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SwitchListTile(
              key: const Key('includeBills'),
              contentPadding: EdgeInsets.zero,
              title: Text('Include the bills ($n)'),
              subtitle: const Text('Each one on its own page, after the table'),
              value: include,
              onChanged: (v) => set(() => include = v),
            ),
            SwitchListTile(
              key: const Key('billsHq'),
              contentPadding: EdgeInsets.zero,
              title: const Text('High quality photos'),
              subtitle: const Text(
                'Off: photos shrunk to about 300 KB each, still readable. '
                'On: full size, a much bigger file.',
              ),
              value: hq,
              onChanged: include ? (v) => set(() => hq = v) : null,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(c).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('makeClaimsPdf'),
            onPressed: () => Navigator.of(c).pop((include: include, hq: hq)),
            child: const Text('Make PDF'),
          ),
        ],
      ),
    ),
  );
}

import 'dart:io';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nectar_core/nectar_core.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

import '../ui/format.dart';
import '../ui/widgets.dart';

/// "Rs 1,234.50": the PDF's built-in font has no rupee sign.
String _rs(Paise p) => 'Rs ${formatInr(p, symbol: false)}';

/// Builds the claims PDF on this device.
Future<Uint8List> buildClaimsPdf({
  required List<CompanyClaims> groups,
  required String title,
  required String period,
  required DateTime made,
}) async {
  final doc = pw.Document(title: title, creator: 'Nectar');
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
            headers: ['Date', 'Description', 'Company', 'Stage', 'Amount'],
            data: [
              for (final e in g.entries)
                [
                  fullDate(e.txn.date),
                  e.txn.description,
                  e.company,
                  e.txn.claim.label,
                  _rs(e.txn.amount),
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
            },
          ),
          pw.SizedBox(height: 4),
          pw.Align(
            alignment: pw.Alignment.centerRight,
            child: pw.Text(
              'Total ${_rs(g.entries.fold(0, (t, e) => t + e.txn.amount))}',
              style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
            ),
          ),
        ],
      ],
    ),
  );
  return doc.save();
}

/// Makes the PDF and saves it (Mac) or opens the share sheet (phone).
Future<void> exportClaimsPdf(
  BuildContext context, {
  required List<CompanyClaims> groups,
  required String title,
  required String period,
}) async {
  final made = DateTime.now();
  final bytes = await buildClaimsPdf(
    groups: groups,
    title: title,
    period: period,
    made: made,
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

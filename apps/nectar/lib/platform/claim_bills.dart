// The bills attached to claimed entries, made ready to go inside the
// claims PDF: photos (shrunk unless high quality is asked for), PDF bills
// as page pictures, and a note for anything that can't go in.

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:nectar_core/nectar_core.dart';
import 'package:pdfrx/pdfrx.dart';

import '../state/app_state.dart';

/// One bill in the report, numbered so the table can point to it.
class ClaimBill {
  ClaimBill({
    required this.no,
    required this.entry,
    required this.name,
    this.pages = const [],
    this.note,
  });
  final int no;
  final ClaimEntry entry;
  final String name;

  /// JPEG pictures, one per page.
  final List<Uint8List> pages;

  /// Why it couldn't go in, when [pages] is empty.
  final String? note;
}

/// Longest side of a shrunk photo, in pixels: sharp enough to read a bill.
const _shrinkTo = 1600;

/// A photo, turned the right way up, as JPEG. Shrunk to about 300 KB
/// unless [hq]. Null if it isn't a picture this can read (e.g. HEIC).
Uint8List? photoForReport((Uint8List, bool) args) {
  final (bytes, hq) = args;
  var image = img.decodeImage(bytes);
  if (image == null) return null;
  image = img.bakeOrientation(image);
  final long = image.width > image.height ? image.width : image.height;
  if (!hq && long > _shrinkTo) {
    image = image.width >= image.height
        ? img.copyResize(image, width: _shrinkTo)
        : img.copyResize(image, height: _shrinkTo);
  }
  return img.encodeJpg(image, quality: hq ? 92 : 72);
}

Uint8List _bgraToJpeg((Uint8List, int, int, int) a) {
  final (px, w, h, q) = a;
  final image = img.Image.fromBytes(
    width: w,
    height: h,
    bytes: px.buffer,
    numChannels: 4,
    order: img.ChannelOrder.bgra,
  );
  return img.encodeJpg(image, quality: q);
}

/// Set when the PDF engine is ready (tests start it their own way).
bool pdfReady = false;

/// The pages of a PDF bill as pictures (at most 20).
Future<List<Uint8List>> pdfForReport(Uint8List bytes, bool hq) async {
  if (!pdfReady) {
    await pdfrxFlutterInitialize();
    pdfReady = true;
  }
  final doc = await PdfDocument.openData(bytes);
  try {
    final dpi = hq ? 200 : 130;
    final out = <Uint8List>[];
    for (final p in doc.pages.take(20)) {
      final w = p.width * dpi / 72, h = p.height * dpi / 72;
      final r = await p.render(fullWidth: w, fullHeight: h);
      if (r == null) continue;
      try {
        out.add(
          await compute(_bgraToJpeg, (
            Uint8List.fromList(r.pixels),
            r.width,
            r.height,
            hq ? 90 : 75,
          )),
        );
      } finally {
        r.dispose();
      }
    }
    return out;
  } finally {
    await doc.dispose();
  }
}

/// Every bill on the entries in [groups], in table order.
Future<List<ClaimBill>> billsFor(
  AppState s,
  List<CompanyClaims> groups, {
  required bool highQuality,
}) async {
  final out = <ClaimBill>[];
  for (final g in groups) {
    for (final e in g.entries) {
      for (final a in s.book!.filesFor('txn:${e.txn.id}')) {
        final no = out.length + 1;
        final f = s.files.openableNow(a) ?? await s.files.openable(a);
        if (f == null) {
          out.add(
            ClaimBill(
              no: no,
              entry: e,
              name: a.name,
              note:
                  'Not on this device. Make the report on the Mac to include '
                  'it, or use "Get from Mac" on the entry first.',
            ),
          );
          continue;
        }
        final bytes = await f.readAsBytes();
        List<Uint8List> pages = const [];
        String? note;
        if (a.isImage) {
          final p = await compute(photoForReport, (bytes, highQuality));
          if (p == null) {
            note =
                'This kind of photo (${a.ext.toUpperCase()}) can\'t go in a PDF.';
          } else {
            pages = [p];
          }
        } else if (a.isPdf) {
          try {
            pages = await pdfForReport(bytes, highQuality);
          } catch (_) {
            note = 'This PDF couldn\'t be read (it may have a password).';
          }
        } else {
          note =
              '${a.ext.toUpperCase()} files can\'t go inside a PDF'
              '${a.drivePath == null ? '.' : '. It\'s in Google Drive: Nectar/${a.drivePath}'}';
        }
        out.add(
          ClaimBill(no: no, entry: e, name: a.name, pages: pages, note: note),
        );
      }
    }
  }
  return out;
}

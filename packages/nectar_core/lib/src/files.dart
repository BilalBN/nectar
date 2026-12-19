// Bills, invoices and other files attached to entries.
//
// Where a file lives:
// - Google Drive (through the Mac's Drive folder) is its real home, as the
//   plain original anyone can open.
// - The sync server only relays it: a file added on the phone waits there,
//   compressed and encrypted, until the Mac saves it into Drive and deletes
//   it. A phone that wants a Mac-added file asks for it the same way.
// - Each device keeps the files it added or fetched.
//
// What syncs is only this small record.
import 'dart:typed_data';

import 'package:archive/archive.dart' hide Sha256;
import 'package:cryptography/cryptography.dart';

import 'book.dart';
import 'money.dart';

/// How a file was squeezed before encryption. Always lossless: unpacking
/// gives back the original, byte for byte.
enum Packing { none, zstd, bzip2 }

class Attachment {
  Attachment({
    required this.id,
    required this.owner,
    required this.name,
    required this.size,
    required this.sha256,
    required this.added,
    this.packing = Packing.none,
    this.packedSize,
    this.drivePath,
    this.onServer = false,
    this.wantedBy,
  });

  final String id;

  /// What it's attached to: `txn:ID` (a ledger entry, also a tagged
  /// business payment) or a business record key such as `bdoc:ID`,
  /// `breceipt:ID`, `bpay:ID`, `bexpense:ID`.
  final String owner;

  /// The file's own name, e.g. "INV-123.pdf".
  final String name;

  /// Original size in bytes.
  final int size;

  /// Fingerprint of the original, hex. The same file isn't stored twice.
  final String sha256;
  final DateTime added;

  /// How the relayed copy was packed, and its size.
  final Packing packing;
  final int? packedSize;

  /// Where it was saved in Google Drive, inside the Nectar folder
  /// (e.g. "Business/2026-10/2026-10-05 Manbal.ai INV-123.pdf"). Null
  /// until a Mac has saved it there.
  final String? drivePath;

  /// An encrypted copy is waiting on the sync server.
  final bool onServer;

  /// A device (id) asked a Mac to send it through the server.
  final String? wantedBy;

  bool get inDrive => drivePath != null;

  String get ext {
    final i = name.lastIndexOf('.');
    return i < 0 ? '' : name.substring(i + 1).toLowerCase();
  }

  bool get isImage =>
      const {'jpg', 'jpeg', 'png', 'heic', 'webp', 'gif'}.contains(ext);
  bool get isPdf => ext == 'pdf';

  String get mime => switch (ext) {
    'pdf' => 'application/pdf',
    'jpg' || 'jpeg' => 'image/jpeg',
    'png' => 'image/png',
    'heic' => 'image/heic',
    'webp' => 'image/webp',
    'gif' => 'image/gif',
    'doc' => 'application/msword',
    'docx' =>
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'xls' => 'application/vnd.ms-excel',
    'xlsx' =>
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'csv' => 'text/csv',
    'txt' => 'text/plain',
    _ => 'application/octet-stream',
  };

  Attachment copyWith({
    String? owner,
    String? name,
    int? size,
    String? sha256,
    Packing? packing,
    int? packedSize,
    String? drivePath,
    bool? onServer,
    String? wantedBy,
    bool clearWanted = false,
  }) => Attachment(
    id: id,
    owner: owner ?? this.owner,
    name: name ?? this.name,
    size: size ?? this.size,
    sha256: sha256 ?? this.sha256,
    added: added,
    packing: packing ?? this.packing,
    packedSize: packedSize ?? this.packedSize,
    drivePath: drivePath ?? this.drivePath,
    onServer: onServer ?? this.onServer,
    wantedBy: clearWanted ? null : (wantedBy ?? this.wantedBy),
  );
}

Map<String, Object?> attachmentToJson(Attachment a) => {
  'id': a.id,
  'owner': a.owner,
  'name': a.name,
  'size': a.size,
  'sha': a.sha256,
  'added': a.added.toUtc().toIso8601String(),
  if (a.packing != Packing.none) 'packing': a.packing.name,
  'packedSize': ?a.packedSize,
  'drive': ?a.drivePath,
  if (a.onServer) 'onServer': true,
  'wantedBy': ?a.wantedBy,
};

Attachment attachmentFromJson(Map<String, Object?> j) => Attachment(
  id: j['id'] as String,
  owner: j['owner'] as String,
  name: j['name'] as String,
  size: j['size'] as int,
  sha256: j['sha'] as String,
  added: DateTime.parse(j['added'] as String),
  packing: Packing.values.firstWhere(
    (p) => p.name == j['packing'],
    orElse: () => Packing.none,
  ),
  packedSize: j['packedSize'] as int?,
  drivePath: j['drive'] as String?,
  onServer: j['onServer'] as bool? ?? false,
  wantedBy: j['wantedBy'] as String?,
);

/// The owner key for a business record. Records that are really tagged
/// ledger entries (ids like `txn:ID`) belong to the entry itself, so a
/// bill stays with it whichever way you look at it.
String ownerKeyFor(String kind, String id) =>
    id.startsWith('txn:') ? id : '$kind:$id';

extension BookFiles on NectarBook {
  List<Attachment> filesFor(String owner) => [
    for (final a in attachments)
      if (a.owner == owner) a,
  ];

  Attachment? file(String id) {
    for (final a in attachments) {
      if (a.id == id) return a;
    }
    return null;
  }
}

// --------------------------------------------------------------- packing

class PackedFile {
  PackedFile(this.bytes, this.packing);
  final Uint8List bytes;
  final Packing packing;
}

/// Squeezes [original] as small as it goes without losing a bit: tries
/// zstd at its highest level, and bzip2 on smaller files, and keeps the
/// smallest. Photos and PDFs are already compressed inside, so they may
/// not shrink at all; then they're kept as they are.
PackedFile packLossless(List<int> original) {
  final raw = Uint8List.fromList(original);
  var best = PackedFile(raw, Packing.none);
  void consider(Packing p, Uint8List Function() make) {
    try {
      final out = make();
      // Worth it only when it saves at least 1%.
      if (out.length < best.bytes.length && out.length < raw.length * 0.99) {
        best = PackedFile(out, p);
      }
    } catch (_) {
      // An encoder failing just means that one isn't used.
    }
  }

  consider(
    Packing.zstd,
    () => ZstdEncoder(level: zstdMaxLevel).encodeBytes(raw),
  );
  if (raw.length <= 3 * 1024 * 1024) {
    consider(Packing.bzip2, () => BZip2Encoder().encodeBytes(raw));
  }
  return best;
}

Uint8List unpackFile(List<int> bytes, Packing packing) => switch (packing) {
  Packing.none => Uint8List.fromList(bytes),
  Packing.zstd => ZstdDecoder().decodeBytes(bytes),
  Packing.bzip2 => BZip2Decoder().decodeBytes(bytes),
};

Future<String> sha256Hex(List<int> bytes) async {
  final h = await Sha256().hash(bytes);
  return [for (final b in h.bytes) b.toRadixString(16).padLeft(2, '0')].join();
}

// -------------------------------------------------------- Drive names

/// Where a file goes inside the Nectar folder in Google Drive:
/// "Business/2026-10/2026-10-05 Manbal.ai INV-123 Rs 30,240.pdf" or
/// "Personal/2026-11/2026-11-02 Amazon Rs 1,299.jpg".
String drivePathFor(NectarBook book, Attachment a) {
  final o = describeOwner(book, a.owner);
  final d = o.date ?? a.added;
  String two(int n) => n.toString().padLeft(2, '0');
  final day = '${d.year}-${two(d.month)}-${two(d.day)}';
  final stem = a.name.contains('.')
      ? a.name.substring(0, a.name.lastIndexOf('.'))
      : a.name;
  final parts = <String>[
    day,
    if (o.title.isNotEmpty) o.title,
    if (o.number != null && !stem.contains(o.number!)) o.number!,
    if (o.amount != null && o.amount! > 0)
      'Rs ${formatInr(o.amount! - o.amount! % 100, symbol: false)}',
    // The file's own name, unless it's a camera name like IMG_2041.
    if (!RegExp(
      r'^(img|image|scan|photo|pxl|dsc|screenshot)[-_ ]?\d',
      caseSensitive: false,
    ).hasMatch(stem))
      stem,
  ];
  var name = _safe(parts.join(' '));
  if (name.length > 120) name = name.substring(0, 120).trim();
  final ext = a.ext.isEmpty ? '' : '.${a.ext}';
  return '${o.business ? 'Business' : 'Personal'}/${d.year}-${two(d.month)}/'
      '$name$ext';
}

String _safe(String s) => s
    .replaceAll(RegExp(r'[/\\:*?"<>|\n\r\t]'), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

typedef OwnerInfo = ({
  DateTime? date,
  String title,
  String? number,
  Paise? amount,
  bool business,
});

/// A short description of what a file is attached to.
OwnerInfo describeOwner(NectarBook book, String owner) {
  final colon = owner.indexOf(':');
  final kind = colon < 0 ? owner : owner.substring(0, colon);
  final id = colon < 0 ? '' : owner.substring(colon + 1);
  final b = book.business;
  String vendorName(String? vid) {
    for (final v in b.vendors) {
      if (v.id == vid) return v.name;
    }
    return '';
  }

  String projectCode(String? pid) => b.project(pid)?.code ?? '';
  switch (kind) {
    case 'txn':
      for (final t in book.txns) {
        if (t.id == id) {
          final tag = t.business;
          return (
            date: t.date,
            title: tag == null
                ? t.description
                : [
                    projectCode(tag.projectId),
                    if (tag.vendorId != null) vendorName(tag.vendorId),
                    if (tag.vendorId == null) t.description,
                  ].where((s) => s.isNotEmpty).join(' '),
            number: tag?.docNo,
            amount: t.amount,
            business: tag != null,
          );
        }
      }
    case 'bdoc':
      for (final d in b.documents) {
        if (d.id == id) {
          return (
            date: d.date,
            title: [
              projectCode(d.projectId),
              vendorName(d.vendorId),
              d.type.label,
            ].where((s) => s.isNotEmpty).join(' '),
            number: d.number,
            amount: d.amount,
            business: true,
          );
        }
      }
    case 'breceipt':
      for (final r in b.receipts) {
        if (r.id == id) {
          return (
            date: r.date,
            title: [
              projectCode(r.projectId),
              r.description,
            ].where((s) => s.isNotEmpty).join(' '),
            number: r.invoiceNo,
            amount: r.amount,
            business: true,
          );
        }
      }
    case 'bpay':
      for (final p in b.payments) {
        if (p.id == id) {
          return (
            date: p.date,
            title: [
              projectCode(p.projectId),
              vendorName(p.vendorId),
            ].where((s) => s.isNotEmpty).join(' '),
            number: p.vendorInvoiceNo,
            amount: p.net,
            business: true,
          );
        }
      }
    case 'bexpense':
      for (final e in b.expenses) {
        if (e.id == id) {
          return (
            date: e.date,
            title: [
              projectCode(e.projectId),
              e.item,
            ].where((s) => s.isNotEmpty).join(' '),
            number: null,
            amount: e.amount,
            business: true,
          );
        }
      }
  }
  return (date: null, title: '', number: null, amount: null, business: false);
}

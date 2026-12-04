import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:nectar_core/nectar_core.dart';

/// Asks for the Personal Finance workbook and returns its bytes.
Future<List<int>?> pickSheet() async {
  final file = await openFile(
    acceptedTypeGroups: const [
      XTypeGroup(
        label: 'Excel workbook',
        extensions: ['xlsx'],
        uniformTypeIdentifiers: ['org.openxmlformats.spreadsheetml.sheet'],
      ),
    ],
  );
  return file?.readAsBytes();
}

/// Asks for a Nectar backup (.json) and reads it.
Future<NectarBook?> pickBackup() async {
  final file = await openFile(
    acceptedTypeGroups: const [
      XTypeGroup(
        label: 'Nectar backup',
        extensions: ['json'],
        uniformTypeIdentifiers: ['public.json'],
      ),
    ],
  );
  if (file == null) return null;
  return bookFromJson(
    jsonDecode(await file.readAsString()) as Map<String, Object?>,
  );
}

/// Saves a full copy of the book where you choose. Returns the path.
Future<String?> exportBackup(NectarBook book, DateTime today) async {
  final name = 'nectar-backup-${today.toIso8601String().substring(0, 10)}.json';
  final loc = await getSaveLocation(suggestedName: name);
  if (loc == null) return null;
  final text = const JsonEncoder.withIndent(' ').convert(bookToJson(book));
  await File(loc.path).writeAsString(text);
  return loc.path;
}

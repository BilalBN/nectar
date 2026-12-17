// Bills, invoices and other files on an entry: attach, see where each one
// is, open it, and the "Bills and files" settings.
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nectar_core/nectar_core.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../state/app_state.dart';
import 'business/common.dart' show muted;
import 'info.dart';
import 'theme.dart';
import 'widgets.dart';

bool get _phone => Platform.isAndroid || Platform.isIOS;

IconData _icon(Attachment a) => a.isPdf
    ? Icons.picture_as_pdf_outlined
    : a.isImage
    ? Icons.image_outlined
    : switch (a.ext) {
        'doc' || 'docx' => Icons.description_outlined,
        'xls' || 'xlsx' || 'csv' => Icons.grid_on,
        _ => Icons.insert_drive_file_outlined,
      };

String sizeText(int bytes) => bytes < 1024 * 1024
    ? '${(bytes / 1024).ceil()} KB'
    : '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';

/// The files on [owner], each tappable, and an Attach button.
class FilesStrip extends StatelessWidget {
  const FilesStrip({
    super.key,
    required this.state,
    required this.owner,
    this.label = 'Bills and files',
  });
  final AppState state;
  final String owner;
  final String label;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([state, state.files]),
    builder: (context, _) {
      final list = state.book!.filesFor(owner);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(Icons.attach_file, size: 16, color: NColors.muted),
              const SizedBox(width: 4),
              Text(
                list.isEmpty ? label : '$label (${list.length})',
                style: TextStyle(fontSize: 12, color: NColors.muted),
              ),
              const SizedBox(width: 4),
              const InfoDot(
                'Files are kept in Google Drive by your Mac. From the phone '
                'they travel through your server, compressed and encrypted, '
                'and are deleted from it once the Mac has them.',
                size: 13,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final a in list) _FileChip(state: state, a: a),
              _AttachButton(state: state, owner: owner),
            ],
          ),
        ],
      );
    },
  );
}

class _FileChip extends StatelessWidget {
  const _FileChip({required this.state, required this.a});
  final AppState state;
  final Attachment a;

  @override
  Widget build(BuildContext context) {
    final busy = state.files.busy.contains(a.id);
    return InputChip(
      key: Key('file-${a.id}'),
      avatar: busy
          ? const SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Icon(_icon(a), size: 18, color: NColors.ink),
      label: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 180),
        child: Text(a.name, overflow: TextOverflow.ellipsis),
      ),
      tooltip: sizeText(a.size),
      onPressed: () => openAttachment(context, state, a),
      deleteIcon: Icon(
        a.inDrive ? Icons.cloud_done_outlined : Icons.cloud_upload_outlined,
        size: 16,
        color: a.inDrive ? NColors.accent : NColors.muted,
      ),
      onDeleted: () => openAttachment(context, state, a),
      deleteButtonTooltipMessage: a.inDrive
          ? 'In Google Drive'
          : 'Not in Google Drive yet',
    );
  }
}

class _AttachButton extends StatelessWidget {
  const _AttachButton({required this.state, required this.owner});
  final AppState state;
  final String owner;

  Future<void> _files(BuildContext context) async {
    final picked = await openFiles();
    for (final f in picked) {
      await state.files.add(owner, f.name, await f.readAsBytes());
    }
    if (context.mounted && picked.isNotEmpty) {
      showMessage(
        context,
        picked.length == 1
            ? 'Attached ${picked.single.name}'
            : 'Attached ${picked.length} files',
      );
    }
  }

  Future<void> _photo(BuildContext context, ImageSource source) async {
    final picker = ImagePicker();
    // Full quality: nothing is lost before Nectar's lossless packing.
    final shots = source == ImageSource.camera
        ? [?await picker.pickImage(source: source, requestFullMetadata: false)]
        : await picker.pickMultiImage(requestFullMetadata: false);
    for (final x in shots) {
      await state.files.add(owner, x.name, await x.readAsBytes());
    }
  }

  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
    key: const Key('attachFile'),
    tooltip: 'Attach a bill or file',
    onSelected: (v) => switch (v) {
      'camera' => _photo(context, ImageSource.camera),
      'gallery' => _photo(context, ImageSource.gallery),
      _ => _files(context),
    },
    itemBuilder: (_) => [
      if (_phone) ...[
        const PopupMenuItem(
          value: 'camera',
          child: ListTile(
            dense: true,
            leading: Icon(Icons.photo_camera_outlined),
            title: Text('Take a photo'),
          ),
        ),
        const PopupMenuItem(
          value: 'gallery',
          child: ListTile(
            dense: true,
            leading: Icon(Icons.photo_library_outlined),
            title: Text('From photos'),
            subtitle: Text('Tap several to attach them together'),
          ),
        ),
      ],
      PopupMenuItem(
        value: 'files',
        child: ListTile(
          dense: true,
          leading: const Icon(Icons.folder_open),
          title: const Text('Choose files (PDF, Word, images…)'),
          subtitle: Text(
            _phone
                ? 'Several at once: long-press the first, then tap the rest'
                : 'Several at once: hold ⌘ and click each',
          ),
        ),
      ),
    ],
    child: Chip(
      avatar: Icon(Icons.add, size: 18, color: NColors.biz),
      label: Text('Attach', style: TextStyle(color: NColors.biz)),
    ),
  );
}

/// Opens a file: shown in Nectar if it's a picture or a PDF, else in
/// another app. A file this device doesn't have can be asked for.
Future<void> openAttachment(
  BuildContext context,
  AppState s,
  Attachment a,
) async {
  final f = s.files.openableNow(a) ?? await s.files.openable(a);
  if (!context.mounted) return;
  if (f == null) {
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(a.name),
        content: Text(
          [
            s.files.whereIs(a, here: false),
            if (a.drivePath != null) 'Google Drive: Nectar/${a.drivePath}',
            sizeText(a.size),
          ].join('\n'),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              Navigator.of(c).pop();
              await _confirmRemove(context, s, a);
            },
            child: const Text('Remove'),
          ),
          if (s.isSyncSetUp && a.wantedBy == null)
            FilledButton(
              key: const Key('getFromMac'),
              onPressed: () async {
                Navigator.of(c).pop();
                await s.files.request(a);
                if (context.mounted) {
                  showMessage(
                    context,
                    'Asked the Mac. It arrives once the Mac next syncs.',
                  );
                }
              },
              child: const Text('Get from Mac'),
            )
          else
            TextButton(
              onPressed: () => Navigator.of(c).pop(),
              child: const Text('OK'),
            ),
        ],
      ),
    );
    return;
  }
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => _Viewer(state: s, a: a, file: f),
    ),
  );
}

Future<void> _confirmRemove(
  BuildContext context,
  AppState s,
  Attachment a,
) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text('Remove ${a.name}?'),
      content: Text(
        a.inDrive
            ? 'It comes off this entry. The copy in Google Drive stays.'
            : 'It comes off this entry, on every device.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(c).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('confirmRemoveFile'),
          onPressed: () => Navigator.of(c).pop(true),
          child: const Text('Remove'),
        ),
      ],
    ),
  );
  if (ok == true) await s.files.remove(a);
}

Future<void> _openElsewhere(Attachment a, File f) async {
  if (_phone) {
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(f.path, mimeType: a.mime, name: a.name)],
      ),
    );
  } else {
    await launchUrl(Uri.file(f.path));
  }
}

class _Viewer extends StatelessWidget {
  const _Viewer({required this.state, required this.a, required this.file});
  final AppState state;
  final Attachment a;
  final File file;

  @override
  Widget build(BuildContext context) {
    final body = a.isImage
        ? InteractiveViewer(maxScale: 6, child: Center(child: Image.file(file)))
        : a.isPdf
        ? PdfViewer.file(file.path)
        : Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(_icon(a), size: 56, color: NColors.muted),
                const SizedBox(height: 12),
                Text(
                  a.name,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 4),
                muted(sizeText(a.size)),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: () => _openElsewhere(a, file),
                  icon: const Icon(Icons.open_in_new, size: 18),
                  label: Text(_phone ? 'Open with…' : 'Open'),
                ),
              ],
            ),
          );
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(a.name, overflow: TextOverflow.ellipsis),
            Text(
              '${sizeText(a.size)} · ${state.files.whereIs(a, here: true)}',
              style: TextStyle(fontSize: 12, color: NColors.muted),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: _phone ? 'Share or open with' : 'Open in another app',
            onPressed: () => _openElsewhere(a, file),
            icon: Icon(_phone ? Icons.share_outlined : Icons.open_in_new),
          ),
          IconButton(
            key: const Key('removeFile'),
            tooltip: 'Remove from this entry',
            onPressed: () async {
              await _confirmRemove(context, state, a);
              if (context.mounted && state.book!.file(a.id) == null) {
                Navigator.of(context).pop();
              }
            },
            icon: const Icon(Icons.delete_outline),
          ),
        ],
      ),
      body: body,
    );
  }
}

// ------------------------------------------------------------ settings

/// Settings → Bills and files.
class FilesSettings extends StatelessWidget {
  const FilesSettings({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([state, state.files]),
    builder: (context, _) {
      final v = state.files;
      final all = state.book!.attachments;
      final waiting = all.where((a) => !a.inDrive).length;
      final mac = Platform.isMacOS;
      return Panel(
        key: const Key('filesSettings'),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SectionTitle(
              'Bills and files',
              info:
                  'Attach bills, invoices, PDFs, Word files and photos to any '
                  'entry. Your Mac keeps every file in Google Drive, as the '
                  'original. Files from the phone pass through your server '
                  'compressed (without losing anything) and encrypted, and '
                  'are deleted from it once the Mac has them.',
            ),
            Text(
              '${all.length} ${all.length == 1 ? 'file' : 'files'}'
              '${waiting == 0 ? ', all in Google Drive' : ', $waiting not in Google Drive yet'}',
              style: const TextStyle(fontSize: 13),
            ),
            if (v.lastError != null) ...[
              const SizedBox(height: 6),
              Text(
                v.lastError!,
                style: TextStyle(fontSize: 12, color: NColors.danger),
              ),
            ],
            const SizedBox(height: 12),
            if (mac || v.keepsDrive) ...[
              Text(
                v.drivePath == null
                    ? 'Google Drive folder: not set'
                    : 'Google Drive folder: ${v.drivePath}/Nectar',
                style: const TextStyle(fontWeight: FontWeight.w500),
              ),
              const SizedBox(height: 2),
              muted(
                'Pick "My Drive" inside your Google Drive folder (Finder '
                'sidebar → Google Drive). Nectar makes a Nectar folder in it.',
                size: 12,
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  FilledButton.tonal(
                    key: const Key('pickDrive'),
                    onPressed: () async {
                      final p = await getDirectoryPath(
                        confirmButtonText: 'Use this folder',
                      );
                      if (p != null) await v.setDriveFolder(p);
                    },
                    child: Text(
                      v.drivePath == null ? 'Choose folder' : 'Change',
                    ),
                  ),
                  if (v.drivePath != null)
                    TextButton(
                      onPressed: v.clearDriveFolder,
                      child: const Text('Stop saving here'),
                    ),
                ],
              ),
            ] else
              Row(
                children: [
                  Expanded(
                    child: muted(
                      'Files you attach here stay on this phone too. Free up '
                      'space by removing the ones already in Google Drive; '
                      'you can get them back from the Mac.',
                      size: 12,
                    ),
                  ),
                  const SizedBox(width: 12),
                  OutlinedButton(
                    key: const Key('clearSaved'),
                    onPressed: () async {
                      final freed = await v.clearSaved();
                      if (context.mounted) {
                        showMessage(context, 'Freed ${sizeText(freed)}');
                      }
                    },
                    child: const Text('Free up space'),
                  ),
                ],
              ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const Key('moveFilesNow'),
                onPressed: v.running
                    ? null
                    : () async {
                        await state.syncNow();
                        await v.process();
                      },
                icon: const Icon(Icons.sync, size: 16),
                label: Text(v.running ? 'Moving files…' : 'Move files now'),
              ),
            ),
          ],
        ),
      );
    },
  );
}

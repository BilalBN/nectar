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
import '../platform/gallery.dart';
import '../state/file_vault.dart';
import 'business/common.dart' show muted;
import 'format.dart';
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
      final bytes = await x.readAsBytes();
      await state.files.add(owner, x.name, bytes);
      // Taken here: the gallery keeps a copy too.
      if (source == ImageSource.camera) {
        await keepInGallery(state, bytes, ext: _ext(x.name));
      }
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
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${all.length} ${all.length == 1 ? 'file' : 'files'}'
                    '${waiting == 0 ? ', all in Google Drive' : ', $waiting not in Google Drive yet'}',
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
                if (waiting > 0)
                  TextButton(
                    key: const Key('showWaiting'),
                    onPressed: () => showWaitingFiles(context, state),
                    child: const Text('See which'),
                  ),
              ],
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
            if (!mac && Platform.isAndroid) ...[
              const SizedBox(height: 8),
              SwitchListTile(
                key: const Key('galleryCopy'),
                contentPadding: EdgeInsets.zero,
                dense: true,
                value: state.galleryCopy,
                onChanged: (v) => state.setPref('galleryCopy', v),
                title: const Text('Keep bill photos in the gallery too'),
                subtitle: const Text(
                  'Photos taken in Nectar are also saved to Pictures/Nectar '
                  'on this phone.',
                ),
              ),
            ],
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: muted(
                    'Files move by themselves after each sync while Nectar is '
                    'open on both devices. Nothing to press.',
                    size: 12,
                  ),
                ),
                TextButton.icon(
                  key: const Key('moveFilesNow'),
                  onPressed: v.running
                      ? null
                      : () async {
                          await state.syncNow();
                          await v.process();
                        },
                  icon: const Icon(Icons.sync, size: 16),
                  label: Text(v.running ? 'Checking…' : 'Check now'),
                ),
              ],
            ),
          ],
        ),
      );
    },
  );
}

/// The files not in Google Drive yet, where each one is, and what it's
/// waiting for. A copy that was lost can be attached again.
Future<void> showWaitingFiles(BuildContext context, AppState s) =>
    showDialog<void>(
      context: context,
      builder: (_) => _WaitingFiles(state: s),
    );

String? _ext(String name) {
  final i = name.lastIndexOf('.');
  return i < 0 ? null : name.substring(i + 1).toLowerCase();
}

class _WaitingFiles extends StatelessWidget {
  const _WaitingFiles({required this.state});
  final AppState state;

  String _onEntry(Attachment a) {
    final id = a.owner.startsWith('txn:') ? a.owner.substring(4) : null;
    final t = id == null
        ? null
        : state.book!.txns.where((x) => x.id == id).firstOrNull;
    if (t == null) return 'On a business record';
    return '${shortDate(t.date)} · ${t.description} · ${moneyExact(t.amount)}';
  }

  String _why(FileWhere w) {
    final mac = state.files.keepsDrive;
    return switch (w) {
      FileWhere.inDrive => 'In Google Drive',
      FileWhere.onServer =>
        mac
            ? 'On the server: this Mac saves it on the next sync'
            : 'Sent. The Mac saves it to Drive next time Nectar is open there',
      FileWhere.here => 'On this device: it goes up on the next sync',
      FileWhere.elsewhere =>
        mac
            ? 'Still on your phone: open Nectar there and it comes across. '
                  'If the phone lost it (Nectar reinstalled), attach the '
                  'original again.'
            : 'Not on this phone and never sent. If Nectar was reinstalled '
                  'here, this copy was lost: attach the original again.',
    };
  }

  Future<void> _drop(BuildContext context, Attachment a) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Take this bill off its entry?'),
        content: Text(
          '${a.name} isn\'t on any of your devices. The entry stays; it just '
          'won\'t have this bill, and reports stop waiting for it.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(c).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('confirmDropLost'),
            onPressed: () => Navigator.of(c).pop(true),
            child: const Text('Take it off'),
          ),
        ],
      ),
    );
    if (ok == true) await state.files.remove(a);
  }

  Future<void> _again(BuildContext context, Attachment a) async {
    final f = await openFile();
    if (f == null) return;
    await state.files.replace(a, f.name, await f.readAsBytes());
    if (context.mounted) showMessage(context, 'Attached ${f.name} again');
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([state, state.files]),
    builder: (context, _) {
      final waiting = [
        for (final a in state.book!.attachments)
          if (!a.inDrive) a,
      ];
      return AlertDialog(
        key: const Key('waitingFiles'),
        title: Text(
          waiting.isEmpty
              ? 'All in Google Drive'
              : '${waiting.length} not in Google Drive yet',
        ),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final a in waiting)
                  FutureBuilder<FileWhere>(
                    key: Key('waiting-${a.id}'),
                    future: state.files.where(a),
                    builder: (context, snap) {
                      final w = snap.data;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              a.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            muted(_onEntry(a), size: 12),
                            if (w != null) ...[
                              const SizedBox(height: 2),
                              Text(
                                _why(w),
                                style: TextStyle(
                                  fontSize: 12,
                                  color: w == FileWhere.elsewhere
                                      ? NColors.warn
                                      : NColors.muted,
                                ),
                              ),
                              if (w == FileWhere.elsewhere)
                                Wrap(
                                  spacing: 4,
                                  children: [
                                    TextButton.icon(
                                      key: Key('reattach-${a.id}'),
                                      onPressed: () => _again(context, a),
                                      icon: const Icon(
                                        Icons.attach_file,
                                        size: 16,
                                      ),
                                      label: const Text('Attach again'),
                                    ),
                                    TextButton(
                                      key: Key('dropLost-${a.id}'),
                                      onPressed: () => _drop(context, a),
                                      child: const Text(
                                        'Lost for good: take it off',
                                      ),
                                    ),
                                  ],
                                ),
                            ],
                          ],
                        ),
                      );
                    },
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
        ],
      );
    },
  );
}

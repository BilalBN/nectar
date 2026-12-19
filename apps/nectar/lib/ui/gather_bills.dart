// Before a claims report: every bill must be here. Missing ones are
// fetched (from the server, the Mac's Drive, or the phone that has them)
// and the report waits for them.

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:nectar_core/nectar_core.dart';

import '../platform/claim_bills.dart';
import '../state/app_state.dart';
import 'attachments.dart' show showWaitingFiles;
import 'theme.dart';

/// True once every bill on [groups] is on this device; false if cancelled.
Future<bool> gatherBills(
  BuildContext context,
  AppState s,
  List<CompanyClaims> groups,
) async {
  final missing = await missingBills(s, groups);
  if (missing.isEmpty) return true;
  if (!context.mounted) return false;
  final ok = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => GatherBills(state: s, ids: [for (final a in missing) a.id]),
  );
  return ok ?? false;
}

class GatherBills extends StatefulWidget {
  const GatherBills({super.key, required this.state, required this.ids});
  final AppState state;
  final List<String> ids;

  @override
  State<GatherBills> createState() => _GatherBillsState();
}

class _GatherBillsState extends State<GatherBills> {
  late List<Attachment> waiting = [
    for (final id in widget.ids) ?widget.state.book!.file(id),
  ];
  Timer? _next;
  bool _busy = false;
  bool _closed = false;

  @override
  void initState() {
    super.initState();
    _round();
  }

  Future<void> _round() async {
    if (_busy || _closed) return;
    _busy = true;
    try {
      final left = await fetchBills(widget.state, widget.ids);
      if (!mounted || _closed) return;
      if (left.isEmpty) {
        _closed = true;
        Navigator.of(context).pop(true);
        return;
      }
      setState(() => waiting = left);
    } catch (_) {
      // Tried again on the next round.
    } finally {
      _busy = false;
    }
    if (!_closed && mounted) {
      _next = Timer(const Duration(seconds: 4), _round);
    }
  }

  @override
  void dispose() {
    _closed = true;
    _next?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final n = waiting.length;
    return AlertDialog(
      key: const Key('gatherBills'),
      title: Text('Getting $n ${n == 1 ? 'bill' : 'bills'}'),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Every bill goes into the report, so it waits for '
              '${n == 1 ? 'this one' : 'these'}. It carries on by itself '
              'once ${n == 1 ? 'it arrives' : 'they arrive'}.',
              style: TextStyle(fontSize: 13, color: NColors.muted),
            ),
            const SizedBox(height: 12),
            for (final a in waiting)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(top: 2),
                      child: SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            a.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 13),
                          ),
                          Text(
                            billWait(s, a),
                            style: TextStyle(
                              fontSize: 12,
                              color: NColors.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            if (s.syncError != null)
              Text(
                s.syncError!,
                style: TextStyle(fontSize: 12, color: NColors.danger),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          key: const Key('billLost'),
          onPressed: () => showWaitingFiles(context, s),
          child: const Text('A bill is lost?'),
        ),
        TextButton(
          key: const Key('cancelGather'),
          onPressed: () {
            _closed = true;
            Navigator.of(context).pop(false);
          },
          child: const Text('Cancel'),
        ),
      ],
    );
  }
}

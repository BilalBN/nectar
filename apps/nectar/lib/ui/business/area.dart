// The Business side's frame: the Personal | Business switch, its pages,
// and its quick-add box.
import 'package:material_ui/material_ui.dart';
import 'package:nectar_core/nectar_core.dart';

import '../../state/app_state.dart';
import '../theme.dart';
import 'dashboard.dart';
import 'forms.dart';
import 'pages.dart';
import 'projects.dart';

/// Personal | Business.
class ModeSwitch extends StatelessWidget {
  const ModeSwitch({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final biz = state.businessMode;
    Widget half(String label, bool on, bool toBiz) => Expanded(
      child: GestureDetector(
        key: Key(toBiz ? 'modeBusiness' : 'modePersonal'),
        onTap: () => state.setBusinessMode(toBiz),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(vertical: 7),
          decoration: BoxDecoration(
            color: on ? NColors.surface : Colors.transparent,
            borderRadius: BorderRadius.circular(7),
            border: on ? Border.all(color: NColors.border) : null,
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: on ? FontWeight.w600 : FontWeight.w400,
              color: on ? NColors.ink : NColors.muted,
            ),
          ),
        ),
      ),
    );
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: NColors.field,
        borderRadius: BorderRadius.circular(9),
      ),
      child: Row(
        children: [half('Personal', !biz, false), half('Business', biz, true)],
      ),
    );
  }
}

/// Sidebar entries for the business side.
const bizNav = <(BizSection, String, IconData)>[
  (BizSection.dashboard, 'Dashboard', Icons.space_dashboard_outlined),
  (BizSection.projects, 'Projects', Icons.work_outline),
  (BizSection.vendors, 'Vendors', Icons.groups_outlined),
  (BizSection.money, 'Money in and out', Icons.swap_vert),
  (BizSection.tax, 'GST and TDS', Icons.account_balance_outlined),
  (BizSection.accounts, 'Accounts', Icons.savings_outlined),
  (BizSection.links, 'Ledger links', Icons.link),
];

Widget bizPage(AppState s) => switch (s.bizPage) {
  BizSection.dashboard => BizDashboard(state: s),
  BizSection.projects => ProjectsPage(state: s),
  BizSection.vendors => VendorsPage(state: s),
  BizSection.money => MoneyPage(state: s),
  BizSection.tax => TaxPage(state: s),
  BizSection.accounts => BizAccountsPage(state: s),
  BizSection.links => LinksPage(state: s),
};

/// "Paid Mahesh 10k for IBM from HDFC": opens the right form, filled in,
/// for you to check and save.
Future<void> openBizDraft(BuildContext context, AppState s, String text) async {
  if (text.trim().isEmpty) return;
  final date = s.quick.parse(text).date;
  final d = parseBizEntry(text, s.book!.business, date: date);
  switch (d.kind) {
    case MovementKind.receipt:
      await showReceiptEditor(context, s, draft: d);
    case MovementKind.vendorPayment:
      await showPaymentEditor(context, s, draft: d);
    case MovementKind.transfer:
      await showTransferEditor(context, s, draft: d);
    case MovementKind.expense:
      await showExpenseEditor(context, s, draft: d);
  }
}

class BizQuickAdd extends StatefulWidget {
  const BizQuickAdd({super.key, required this.state, this.focusNode});
  final AppState state;
  final FocusNode? focusNode;
  @override
  State<BizQuickAdd> createState() => _BizQuickAddState();
}

class _BizQuickAddState extends State<BizQuickAdd> {
  final c = TextEditingController();

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  Future<void> go() async {
    final t = c.text;
    c.clear();
    await openBizDraft(context, widget.state, t);
  }

  @override
  Widget build(BuildContext context) => TextField(
    key: const Key('bizQuickAdd'),
    controller: c,
    focusNode: widget.focusNode,
    onSubmitted: (_) => go(),
    textInputAction: TextInputAction.go,
    decoration: InputDecoration(
      hintText: 'Paid Mahesh 10k for IBM from HDFC',
      prefixIcon: const Icon(
        Icons.work_outline,
        size: 20,
        color: NColors.accent,
      ),
      suffixIcon: IconButton(
        tooltip: 'Open the form',
        icon: const Icon(Icons.keyboard_return, size: 20),
        onPressed: go,
      ),
      isDense: true,
      filled: true,
      fillColor: NColors.surface,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: NColors.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: NColors.border),
      ),
    ),
  );
}

/// The phone's business side: its own tabs and quick-add box.
class PhoneBizShell extends StatefulWidget {
  const PhoneBizShell({super.key, required this.state});
  final AppState state;
  @override
  State<PhoneBizShell> createState() => _PhoneBizShellState();
}

class _PhoneBizShellState extends State<PhoneBizShell> {
  AppState get s => widget.state;
  bool more = false;

  static const _tabs = [
    BizSection.dashboard,
    BizSection.projects,
    BizSection.money,
    BizSection.vendors,
  ];

  Future<void> _addSheet() async {
    final pick = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (id, icon, label) in const [
              (
                'project',
                Icons.work_outline,
                'New project (start with an estimate)',
              ),
              ('in', Icons.call_received, 'Money in from a client'),
              ('out', Icons.call_made, 'Payment to a vendor'),
              ('expense', Icons.receipt_outlined, 'Project expense'),
              ('transfer', Icons.swap_horiz, 'Transfer between accounts'),
            ])
              ListTile(
                leading: Icon(icon, color: NColors.accent),
                title: Text(label),
                onTap: () => Navigator.of(ctx).pop(id),
              ),
          ],
        ),
      ),
    );
    if (!mounted || pick == null) return;
    final p = s.openProjectId;
    switch (pick) {
      case 'project':
        await showProjectEditor(context, s);
      case 'in':
        await showReceiptEditor(context, s, projectId: p);
      case 'out':
        await showPaymentEditor(context, s, projectId: p);
      case 'expense':
        await showExpenseEditor(context, s, projectId: p);
      case 'transfer':
        await showTransferEditor(context, s);
    }
  }

  (BizSection, String?, String?)? _seen;

  @override
  Widget build(BuildContext context) {
    // Sent somewhere from a link or a tile: leave the More list.
    final now = (s.bizPage, s.openProjectId, s.openVendorId);
    if (_seen != null && _seen != now) more = false;
    _seen = now;
    final tab = _tabs.indexOf(s.bizPage);
    final i = more || tab < 0 ? 4 : tab;
    final keyboardUp = MediaQuery.viewInsetsOf(context).bottom > 0;
    final page = more
        ? _BizMore(
            state: s,
            onPick: (p) {
              setState(() => more = false);
              s.goBiz(p);
            },
          )
        : bizPage(s);
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            if (!more && tab < 0)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => setState(() => more = true),
                  icon: const Icon(Icons.arrow_back, size: 18),
                  label: const Text('More'),
                ),
              ),
            Expanded(child: page),
            Container(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              decoration: const BoxDecoration(
                color: NColors.ground,
                border: Border(top: BorderSide(color: NColors.border)),
              ),
              child: Row(
                children: [
                  Expanded(child: BizQuickAdd(state: s)),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    key: const Key('bizPhoneAdd'),
                    onPressed: _addSheet,
                    icon: const Icon(Icons.add),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: keyboardUp
          ? null
          : NavigationBar(
              height: 64,
              selectedIndex: i,
              onDestinationSelected: (n) {
                if (n == 4) return setState(() => more = true);
                setState(() => more = false);
                s.goBiz(_tabs[n]);
              },
              destinations: const [
                NavigationDestination(
                  icon: Icon(Icons.space_dashboard_outlined),
                  label: 'Home',
                ),
                NavigationDestination(
                  icon: Icon(Icons.work_outline),
                  label: 'Projects',
                ),
                NavigationDestination(
                  icon: Icon(Icons.swap_vert),
                  label: 'Money',
                ),
                NavigationDestination(
                  icon: Icon(Icons.groups_outlined),
                  label: 'Vendors',
                ),
                NavigationDestination(
                  icon: Icon(Icons.more_horiz),
                  label: 'More',
                ),
              ],
            ),
    );
  }
}

class _BizMore extends StatelessWidget {
  const _BizMore({required this.state, required this.onPick});
  final AppState state;
  final ValueChanged<BizSection> onPick;

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      ModeSwitch(state: state),
      const SizedBox(height: 16),
      Material(
        color: NColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: NColors.border),
        ),
        child: Column(
          children: [
            for (final (p, label, icon) in bizNav.skip(4))
              ListTile(
                key: Key('bizmore-${p.name}'),
                leading: Icon(icon, color: NColors.muted),
                title: Text(label),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => onPick(p),
              ),
            ListTile(
              leading: const Icon(
                Icons.settings_outlined,
                color: NColors.muted,
              ),
              title: const Text('Settings'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () async {
                await state.setBusinessMode(false);
                state.go(Section.settings);
              },
            ),
          ],
        ),
      ),
    ],
  );
}

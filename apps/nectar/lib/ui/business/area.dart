// The Business side's frame: the Personal | Business switch, its pages,
// and its quick-add box.
import 'package:material_ui/material_ui.dart';
import 'package:nectar_core/nectar_core.dart';

import '../../state/app_state.dart';
import '../theme.dart';
import 'dashboard.dart';
import 'forms.dart';
import 'pages.dart';
import 'inbox.dart';
import 'pipeline.dart';
import 'pnl.dart';
import 'projects.dart';

/// Personal | Business, as a sliding switch. The thumb slides across and
/// takes the side's colour: green for personal, deep blue for business.
class ModeSwitch extends StatelessWidget {
  const ModeSwitch({super.key, required this.state});
  final AppState state;

  static const _speed = Duration(milliseconds: 260);

  @override
  Widget build(BuildContext context) {
    final biz = state.businessMode;
    Widget label(String text, bool on, bool toBiz) => Expanded(
      child: GestureDetector(
        key: Key(toBiz ? 'modeBusiness' : 'modePersonal'),
        behavior: HitTestBehavior.opaque,
        onTap: () => state.setBusinessMode(toBiz),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Center(
            child: AnimatedDefaultTextStyle(
              duration: _speed,
              style: DefaultTextStyle.of(context).style.copyWith(
                fontSize: 13,
                fontWeight: on ? FontWeight.w600 : FontWeight.w400,
                color: on ? Colors.white : NColors.muted,
              ),
              child: Text(text),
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
      child: Stack(
        children: [
          Positioned.fill(
            child: AnimatedAlign(
              duration: _speed,
              curve: Curves.easeOutCubic,
              alignment: biz ? Alignment.centerRight : Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: 0.5,
                heightFactor: 1,
                child: AnimatedContainer(
                  duration: _speed,
                  decoration: BoxDecoration(
                    color: biz ? NColors.biz : NColors.accent,
                    borderRadius: BorderRadius.circular(7),
                  ),
                ),
              ),
            ),
          ),
          Row(
            children: [
              label('Personal', !biz, false),
              label('Business', biz, true),
            ],
          ),
        ],
      ),
    );
  }
}

/// Fades between the personal and business sides.
class ModeFade extends StatelessWidget {
  const ModeFade({super.key, required this.business, required this.child});
  final bool business;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: const Duration(milliseconds: 240),
    switchInCurve: Curves.easeOut,
    switchOutCurve: Curves.easeIn,
    layoutBuilder: (current, previous) => Stack(
      alignment: Alignment.topCenter,
      children: [...previous, ?current],
    ),
    child: KeyedSubtree(key: ValueKey(business), child: child),
  );
}

/// Sidebar entries for the business side.
const bizNav = <(BizSection, String, IconData)>[
  (BizSection.dashboard, 'Dashboard', Icons.space_dashboard_outlined),
  (BizSection.projects, 'Projects', Icons.work_outline),
  (BizSection.pipeline, 'Pipeline', Icons.hourglass_empty),
  (BizSection.vendors, 'Vendors', Icons.groups_outlined),
  (BizSection.money, 'Money in and out', Icons.swap_vert),
  (BizSection.pnl, 'Profit and loss', Icons.trending_up),
  (BizSection.tax, 'GST and TDS', Icons.account_balance_outlined),
  (BizSection.accounts, 'Accounts', Icons.savings_outlined),
  (BizSection.toTag, 'To tag', Icons.sell_outlined),
];

Widget bizPage(AppState s) => switch (s.bizPage) {
  BizSection.dashboard => BizDashboard(state: s),
  BizSection.projects => ProjectsPage(state: s),
  BizSection.pipeline => PipelinePage(state: s),
  BizSection.vendors => VendorsPage(state: s),
  BizSection.money => MoneyPage(state: s),
  BizSection.pnl => PnlPage(state: s),
  BizSection.tax => TaxPage(state: s),
  BizSection.accounts => BizAccountsPage(state: s),
  BizSection.toTag => ToTagPage(state: s),
};

/// "Paid Mahesh 10k for IBM from HDFC": opens the right form, filled in,
/// for you to check and save.
Future<void> openBizDraft(BuildContext context, AppState s, String text) async {
  if (text.trim().isEmpty) return;
  final date = s.quick.parse(text).date;
  final d = parseBizEntry(text, s.bizBook, date: date);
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
      prefixIcon: const Icon(Icons.work_outline, size: 20, color: NColors.biz),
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
        borderSide: const BorderSide(color: Color(0xFFC9D3EC)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: NColors.biz, width: 1.5),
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
                leading: Icon(icon, color: NColors.biz),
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
              indicatorColor: NColors.bizTint,
              onDestinationSelected: (n) {
                if (n == 4) return setState(() => more = true);
                setState(() => more = false);
                s.goBiz(_tabs[n]);
              },
              destinations: [
                const NavigationDestination(
                  icon: Icon(Icons.space_dashboard_outlined),
                  label: 'Home',
                ),
                const NavigationDestination(
                  icon: Icon(Icons.work_outline),
                  label: 'Projects',
                ),
                const NavigationDestination(
                  icon: Icon(Icons.swap_vert),
                  label: 'Money',
                ),
                const NavigationDestination(
                  icon: Icon(Icons.groups_outlined),
                  label: 'Vendors',
                ),
                NavigationDestination(
                  icon: Badge(
                    isLabelVisible: s.bizTodo.count > 0,
                    label: Text('${s.bizTodo.count}'),
                    backgroundColor: NColors.biz,
                    child: const Icon(Icons.more_horiz),
                  ),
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
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (p == BizSection.toTag && state.bizTodo.count > 0)
                      Badge(
                        label: Text('${state.bizTodo.count}'),
                        backgroundColor: NColors.biz,
                      ),
                    const Icon(Icons.chevron_right),
                  ],
                ),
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

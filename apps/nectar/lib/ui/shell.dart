import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'package:nectar_core/nectar_core.dart';

import '../state/app_state.dart';
import 'business/area.dart';
import 'business/dashboard.dart';
import 'entry_editor.dart';
import 'global_search.dart';
import 'pages/accounts_page.dart';
import 'pages/cards_page.dart';
import 'pages/categories_page.dart';
import 'pages/claims_page.dart';
import 'pages/dues_page.dart';
import 'pages/home_page.dart';
import 'pages/ledger_page.dart';
import 'pages/review_page.dart';
import 'pages/settings_page.dart';
import 'quick_add.dart';
import 'sync_panel.dart';
import 'theme.dart';

/// Sidebar, quick-add bar and the current page.
class Shell extends StatefulWidget {
  const Shell({super.key, required this.state});
  final AppState state;

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  final quickFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    quickFocus.dispose();
    super.dispose();
  }

  /// ⌘L locks from anywhere: with a form or a dialog open, with focus in
  /// a field, or with nothing focused at all (when the Mac used to beep).
  bool _onKey(KeyEvent e) {
    final k = HardwareKeyboard.instance;
    if (e is! KeyDownEvent ||
        e.logicalKey != LogicalKeyboardKey.keyL ||
        !k.isMetaPressed ||
        k.isControlPressed ||
        k.isAltPressed ||
        k.isShiftPressed) {
      return false;
    }
    final s = widget.state;
    if (!s.lockEnabled) return false;
    // Close any open forms and dialogs, so nothing shows over the lock.
    Navigator.of(context).popUntil((r) => r.isFirst);
    s.lockNow(byHand: true);
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final reviewCount = s.book!.review.length;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyK, meta: true): () =>
            quickFocus.requestFocus(),
        const SingleActivator(LogicalKeyboardKey.keyK, control: true): () =>
            quickFocus.requestFocus(),
        // Search everything.
        const SingleActivator(LogicalKeyboardKey.keyF, meta: true): () =>
            showGlobalSearch(context, s),
        const SingleActivator(LogicalKeyboardKey.keyF, control: true): () =>
            showGlobalSearch(context, s),
      },
      // Something inside must hold focus for the shortcuts to fire, even
      // before you click anywhere.
      child: Focus(
        autofocus: true,
        child: Scaffold(
          body: Row(
            children: [
              _Sidebar(state: s, reviewCount: reviewCount),
              Expanded(
                child: Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.fromLTRB(24, 14, 24, 14),
                      decoration: const BoxDecoration(
                        color: NColors.ground,
                        border: Border(
                          bottom: BorderSide(color: NColors.border),
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 560,
                                ),
                                child: s.businessMode
                                    ? BizQuickAdd(
                                        state: s,
                                        focusNode: quickFocus,
                                      )
                                    : QuickAddBar(
                                        state: s,
                                        focusNode: quickFocus,
                                      ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          IconButton(
                            key: const Key('openSearch'),
                            tooltip: 'Search everything (⌘F)',
                            onPressed: () => showGlobalSearch(context, s),
                            icon: const Icon(Icons.search),
                          ),
                          const SizedBox(width: 8),
                          if (s.businessMode)
                            BizAddButton(
                              state: s,
                              projectId: s.bizPage == BizSection.projects
                                  ? s.openProjectId
                                  : null,
                            )
                          else
                            FilledButton.icon(
                              key: const Key('newEntry'),
                              onPressed: () => EntryEditor.show(
                                context,
                                state: s,
                                draft: Draft(text: '', date: s.today),
                                onSave: s.saveDraft,
                                attachNew: true,
                              ),
                              icon: const Icon(Icons.add, size: 18),
                              label: const Text('Add entry'),
                            ),
                          if (s.saveError != null)
                            Padding(
                              padding: const EdgeInsets.only(left: 12),
                              child: Text(
                                s.saveError!,
                                style: const TextStyle(
                                  color: NColors.danger,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: ModeFade(
                        business: s.businessMode,
                        child: s.businessMode ? bizPage(s) : _page(s),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _page(AppState s) => switch (s.page) {
    Section.home => HomePage(state: s),
    Section.ledger => LedgerPage(state: s),
    Section.accounts => AccountsPage(state: s),
    Section.cards => CardsPage(state: s),
    Section.dues => DuesPage(state: s),
    Section.claims => ClaimsPage(state: s),
    Section.categories => CategoriesPage(state: s),
    Section.review => ReviewPage(state: s),
    Section.settings => SettingsPage(state: s),
  };
}

class _Sidebar extends StatelessWidget {
  const _Sidebar({required this.state, required this.reviewCount});
  final AppState state;
  final int reviewCount;

  @override
  Widget build(BuildContext context) {
    Widget bizItem(BizSection p, String label, IconData icon) {
      final on = state.bizPage == p;
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 1),
        child: Material(
          color: on ? NColors.surface : Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
            side: on
                ? const BorderSide(color: NColors.border)
                : BorderSide.none,
          ),
          child: InkWell(
            key: Key('biznav-${p.name}'),
            borderRadius: BorderRadius.circular(8),
            onTap: () => state.goBiz(p),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
              child: Row(
                children: [
                  Icon(icon, size: 18, color: on ? NColors.biz : NColors.muted),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      label,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: on ? FontWeight.w600 : FontWeight.w400,
                      ),
                    ),
                  ),
                  if (p == BizSection.toTag && state.bizTodo.count > 0)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: NColors.bizTint,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '${state.bizTodo.count}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: NColors.biz,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    Widget item(Section p, String label, IconData icon, {int? badge}) {
      final on = !state.businessMode && state.page == p;
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 1),
        child: Material(
          color: on ? NColors.surface : Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
            side: on
                ? const BorderSide(color: NColors.border)
                : BorderSide.none,
          ),
          child: InkWell(
            key: Key('nav-${p.name}'),
            borderRadius: BorderRadius.circular(8),
            onTap: () async {
              if (state.businessMode) await state.setBusinessMode(false);
              state.go(p);
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
              child: Row(
                children: [
                  Icon(
                    icon,
                    size: 18,
                    color: on ? NColors.accent : NColors.muted,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      label,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: on ? FontWeight.w600 : FontWeight.w400,
                      ),
                    ),
                  ),
                  if (badge != null && badge > 0)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: NColors.warnTint,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '$badge',
                        style: const TextStyle(
                          fontSize: 12,
                          color: NColors.warn,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return AnimatedContainer(
      duration: const Duration(milliseconds: 260),
      width: 220,
      decoration: BoxDecoration(
        color: state.businessMode ? const Color(0xFFECEEF3) : NColors.sidebar,
        border: const Border(right: BorderSide(color: NColors.border)),
      ),
      padding: const EdgeInsets.fromLTRB(12, 20, 12, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 0, 10, 12),
            child: Row(
              children: [
                const Text(
                  'Nectar',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 240),
                    child: state.businessMode
                        ? Container(
                            key: const ValueKey('bizTag'),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: NColors.biz,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: const Text(
                              'Business',
                              maxLines: 1,
                              overflow: TextOverflow.clip,
                              style: TextStyle(
                                fontSize: 11,
                                color: Colors.white,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          )
                        : const SizedBox.shrink(key: ValueKey('personalTag')),
                  ),
                ),
              ],
            ),
          ),
          ModeSwitch(state: state),
          const SizedBox(height: 12),
          if (state.businessMode) ...[
            for (final (p, label, icon) in bizNav) bizItem(p, label, icon),
            item(Section.settings, 'Settings', Icons.settings_outlined),
          ] else ...[
            item(Section.home, 'Home', Icons.home_outlined),
            item(Section.ledger, 'Ledger', Icons.list_alt_outlined),
            item(Section.accounts, 'Accounts', Icons.account_balance_outlined),
            item(Section.cards, 'Cards', Icons.credit_card_outlined),
            item(Section.dues, 'Dues', Icons.swap_horiz),
            item(Section.claims, 'Claims', Icons.receipt_long_outlined),
            item(Section.categories, 'Categories', Icons.donut_large_outlined),
            item(
              Section.review,
              'Needs review',
              Icons.rule_outlined,
              badge: reviewCount,
            ),
            item(Section.settings, 'Settings', Icons.settings_outlined),
          ],
          const Spacer(),
          if (state.lockEnabled)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: OutlinedButton.icon(
                key: const Key('lockButton'),
                onPressed: () => state.lockNow(byHand: true),
                icon: const Icon(Icons.lock_outline, size: 18),
                label: const Text('Lock  ⌘L'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: NColors.ink,
                  side: const BorderSide(color: NColors.border),
                ),
              ),
            ),
          const Divider(),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: state.isSyncSetUp
                ? InkWell(
                    onTap: state.syncNow,
                    child: SyncStatusLine(state: state, compact: true),
                  )
                : Row(
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: state.saveError == null
                              ? NColors.muted
                              : NColors.danger,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          state.saveError == null
                              ? 'Saved here · sync off'
                              : 'Not saved',
                          style: const TextStyle(
                            fontSize: 12,
                            color: NColors.muted,
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

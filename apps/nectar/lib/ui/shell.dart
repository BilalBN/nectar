import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'package:nectar_core/nectar_core.dart';

import '../state/app_state.dart';
import 'business/area.dart';
import 'business/dashboard.dart';
import 'entry_editor.dart';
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
  void dispose() {
    quickFocus.dispose();
    super.dispose();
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
        // Lock right away, like ⌘L in a password manager.
        const SingleActivator(LogicalKeyboardKey.keyL, meta: true): () {
          if (s.lockEnabled) s.lockNow();
        },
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
                          const SizedBox(width: 12),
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
                    Expanded(child: s.businessMode ? bizPage(s) : _page(s)),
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

    return Container(
      width: 220,
      decoration: const BoxDecoration(
        color: NColors.sidebar,
        border: Border(right: BorderSide(color: NColors.border)),
      ),
      padding: const EdgeInsets.fromLTRB(12, 20, 12, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(10, 0, 10, 12),
            child: Text(
              'Nectar',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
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
                onPressed: state.lockNow,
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

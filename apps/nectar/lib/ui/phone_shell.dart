import 'package:material_ui/material_ui.dart';
import 'package:nectar_core/nectar_core.dart';

import '../platform/voice.dart';
import '../state/app_state.dart';
import 'entry_editor.dart';
import 'pages/accounts_page.dart';
import 'pages/cards_page.dart';
import 'pages/dues_page.dart';
import 'pages/home_page.dart';
import 'pages/ledger_page.dart';
import 'pages/review_page.dart';
import 'pages/settings_page.dart';
import 'sync_panel.dart';
import 'theme.dart';
import 'widgets.dart';

/// Phone layout: page, quick-add bar with the mic, and bottom tabs.
class PhoneShell extends StatefulWidget {
  const PhoneShell({super.key, required this.state});
  final AppState state;

  @override
  State<PhoneShell> createState() => _PhoneShellState();
}

class _PhoneShellState extends State<PhoneShell> {
  final typed = TextEditingController();

  AppState get s => widget.state;

  @override
  void dispose() {
    typed.dispose();
    super.dispose();
  }

  int get _tab => switch (s.page) {
    Section.home => 0,
    Section.ledger => 1,
    Section.cards => 2,
    Section.dues => 3,
    _ => 4,
  };

  bool showingMore = false;

  Future<void> _add({String text = '', bool voice = false}) async {
    var sentence = text.trim();
    if (voice) {
      final heard = await listenForEntry(context, s);
      if (heard == null || !mounted) return;
      sentence = heard;
    }
    final draft = sentence.isEmpty
        ? Draft(text: '', date: s.today)
        : s.quick.parse(sentence);
    final saved = await EntryEditor.show(
      context,
      state: s,
      draft: draft,
      heard: sentence,
      onSave: s.saveDraft,
    );
    if (!mounted) return;
    if (saved == true) {
      typed.clear();
      showMessage(context, 'Saved');
    }
  }

  @override
  Widget build(BuildContext context) {
    // A widget button asked for quick add.
    final ask = s.pendingAdd;
    if (ask != null) {
      s.pendingAdd = null;
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _add(voice: ask.voice && voiceSupported),
      );
    }
    final page = switch (s.page) {
      Section.home => HomePage(state: s),
      Section.ledger => LedgerPage(state: s),
      Section.cards => CardsPage(state: s),
      Section.dues => DuesPage(state: s),
      _ when showingMore => _MoreMenu(
        state: s,
        onPick: (p) {
          setState(() => showingMore = false);
          s.go(p);
        },
      ),
      Section.accounts => AccountsPage(state: s),
      Section.review => ReviewPage(state: s),
      Section.settings => SettingsPage(state: s),
    };
    final showBar = s.page == Section.home || s.page == Section.ledger;
    final moreSub = _tab == 4 && !showingMore;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            if (moreSub)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => setState(() => showingMore = true),
                  icon: const Icon(Icons.arrow_back, size: 18),
                  label: const Text('More'),
                ),
              ),
            Expanded(child: page),
          ],
        ),
      ),
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showBar)
            Container(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
              decoration: const BoxDecoration(
                color: NColors.surface,
                border: Border(top: BorderSide(color: NColors.border)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('phoneQuickAdd'),
                      controller: typed,
                      onSubmitted: (t) => _add(text: t),
                      textInputAction: TextInputAction.done,
                      decoration: InputDecoration(
                        hintText: 'Type “450 petrol on Octane”…',
                        filled: true,
                        fillColor: NColors.field,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide.none,
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide.none,
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 14,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: 52,
                    height: 52,
                    child: FloatingActionButton(
                      key: const Key('mic'),
                      heroTag: 'mic',
                      elevation: 0,
                      backgroundColor: NColors.accent,
                      shape: const CircleBorder(),
                      tooltip: voiceSupported ? 'Add by voice' : 'New entry',
                      onPressed: () => _add(voice: voiceSupported),
                      child: Icon(
                        voiceSupported ? Icons.mic : Icons.add,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          NavigationBar(
            height: 64,
            backgroundColor: NColors.surface,
            indicatorColor: NColors.accentTint,
            selectedIndex: _tab,
            labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
            onDestinationSelected: (i) {
              if (i == 4) {
                setState(() => showingMore = true);
                if (_tab != 4) s.go(Section.settings);
                return;
              }
              setState(() => showingMore = false);
              s.go(
                const [
                  Section.home,
                  Section.ledger,
                  Section.cards,
                  Section.dues,
                ][i],
              );
            },
            destinations: [
              const NavigationDestination(
                icon: Icon(Icons.home_outlined),
                label: 'Home',
              ),
              const NavigationDestination(
                icon: Icon(Icons.list_alt_outlined),
                label: 'Ledger',
              ),
              const NavigationDestination(
                icon: Icon(Icons.credit_card_outlined),
                label: 'Cards',
              ),
              const NavigationDestination(
                icon: Icon(Icons.swap_horiz),
                label: 'Dues',
              ),
              NavigationDestination(
                icon: Badge(
                  isLabelVisible: s.book!.review.isNotEmpty,
                  label: Text('${s.book!.review.length}'),
                  child: const Icon(Icons.more_horiz),
                ),
                label: 'More',
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MoreMenu extends StatelessWidget {
  const _MoreMenu({required this.state, required this.onPick});
  final AppState state;
  final ValueChanged<Section> onPick;

  @override
  Widget build(BuildContext context) {
    Widget item(Section p, IconData icon, String label, {String? trailing}) =>
        ListTile(
          key: Key('more-${p.name}'),
          leading: Icon(icon, color: NColors.muted),
          title: Text(label),
          trailing: trailing == null
              ? const Icon(Icons.chevron_right)
              : Chip2.warn(trailing),
          onTap: () => onPick(p),
        );
    final n = state.book!.review.length;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const PageHeader('More'),
        Panel(
          padding: EdgeInsets.zero,
          child: Material(
            type: MaterialType.transparency,
            child: Column(
              children: [
                item(
                  Section.accounts,
                  Icons.account_balance_outlined,
                  'Accounts',
                ),
                item(
                  Section.review,
                  Icons.rule_outlined,
                  'Needs review',
                  trailing: n > 0 ? '$n' : null,
                ),
                item(Section.settings, Icons.settings_outlined, 'Settings'),
                if (state.lockEnabled)
                  ListTile(
                    leading: const Icon(
                      Icons.lock_outline,
                      color: NColors.muted,
                    ),
                    title: const Text('Lock now'),
                    onTap: state.lockNow,
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        if (state.isSyncSetUp)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: InkWell(
              onTap: state.syncNow,
              child: SyncStatusLine(state: state),
            ),
          ),
      ],
    );
  }
}

import 'package:material_ui/material_ui.dart';
import 'package:nectar_core/nectar_core.dart';

import '../platform/voice.dart';
import '../state/app_state.dart';
import 'business/area.dart';
import 'entry_editor.dart';
import 'pages/accounts_page.dart';
import 'pages/cards_page.dart';
import 'pages/categories_page.dart';
import 'pages/claims_page.dart';
import 'pages/dues_page.dart';
import 'pages/regular_page.dart';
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
  final typedFocus = FocusNode();

  AppState get s => widget.state;

  @override
  void dispose() {
    typed.dispose();
    typedFocus.dispose();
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
      attachNew: true,
    );
    if (!mounted) return;
    if (saved == true) {
      typed.clear();
      showMessage(context, 'Saved');
    }
  }

  /// The + button with nothing typed: speak, type or fill in a form.
  Future<void> _addMenu() async {
    final pick = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (voiceSupported)
              ListTile(
                leading: const Icon(Icons.mic_none),
                title: const Text('Say it'),
                subtitle: const Text('"450 petrol on Octane"'),
                onTap: () => Navigator.of(ctx).pop('voice'),
              ),
            ListTile(
              leading: const Icon(Icons.keyboard_outlined),
              title: const Text('Type it'),
              onTap: () => Navigator.of(ctx).pop('type'),
            ),
            ListTile(
              leading: const Icon(Icons.edit_note),
              title: const Text('Fill in the form'),
              onTap: () => Navigator.of(ctx).pop('form'),
            ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    switch (pick) {
      case 'voice':
        await _add(voice: true);
      case 'type':
        typedFocus.requestFocus();
      case 'form':
        await _add();
    }
  }

  @override
  Widget build(BuildContext context) => ModeFade(
    business: s.businessMode,
    child: s.businessMode ? PhoneBizShell(state: s) : _personal(context),
  );

  Widget _personal(BuildContext context) {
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
      Section.regular => RegularPage(state: s),
      _ when showingMore => _MoreMenu(
        state: s,
        onPick: (p) {
          setState(() => showingMore = false);
          s.go(p);
        },
      ),
      Section.accounts => AccountsPage(state: s),
      Section.claims => ClaimsPage(state: s),
      Section.categories => CategoriesPage(state: s),
      Section.review => ReviewPage(state: s),
      Section.settings => SettingsPage(state: s),
    };
    final showBar = const {
      Section.home,
      Section.ledger,
      Section.cards,
      Section.dues,
    }.contains(s.page);
    final moreSub = _tab == 4 && !showingMore;
    final keyboardUp = MediaQuery.viewInsetsOf(context).bottom > 0;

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
            if (showBar)
              Container(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                decoration: BoxDecoration(
                  color: NColors.surface,
                  border: Border(top: BorderSide(color: NColors.border)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: const Key('phoneQuickAdd'),
                        controller: typed,
                        focusNode: typedFocus,
                        onSubmitted: (t) => _add(text: t),
                        textInputAction: TextInputAction.done,
                        decoration: InputDecoration(
                          hintText: 'Type "450 petrol on Octane"',
                          suffixIcon: voiceSupported
                              ? IconButton(
                                  key: const Key('mic'),
                                  tooltip: 'Say it',
                                  icon: const Icon(Icons.mic_none),
                                  onPressed: () => _add(voice: true),
                                )
                              : null,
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
                        key: const Key('addButton'),
                        heroTag: 'add',
                        elevation: 0,
                        backgroundColor: NColors.accent,
                        shape: const CircleBorder(),
                        tooltip: 'Add an entry',
                        onPressed: () => typed.text.trim().isNotEmpty
                            ? _add(text: typed.text)
                            : _addMenu(),
                        child: Icon(Icons.add, color: NColors.onAccent),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
      // The quick-add box sits in the page, not the bottom bar, so it rides
      // up above the keyboard; the tab bar hides while you type.
      bottomNavigationBar: keyboardUp
          ? null
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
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
                item(Section.regular, Icons.event_repeat, 'Regular payments'),
                item(Section.claims, Icons.receipt_long_outlined, 'Claims'),
                item(
                  Section.categories,
                  Icons.donut_large_outlined,
                  'Categories',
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
                    leading: Icon(Icons.lock_outline, color: NColors.muted),
                    title: const Text('Lock now'),
                    onTap: () => state.lockNow(byHand: true),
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

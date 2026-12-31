import 'dart:async';
import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'platform/problem_log.dart';
import 'platform/reminders.dart';
import 'platform/share_in.dart';

import 'platform/device.dart';
import 'state/app_state.dart';
import 'state/store.dart';
import 'ui/lock_screen.dart';
import 'ui/phone_shell.dart';
import 'ui/shared_in.dart';
import 'ui/shell.dart';
import 'ui/theme.dart';
import 'ui/welcome.dart';
import 'ui/widgets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final info = await PackageInfo.fromPlatform();
  final version = '${info.version} (build ${info.buildNumber})';
  ProblemLog.instance
    ..version = version
    ..watch();
  await ProblemLog.instance.open();
  final state = AppState(
    await FileStore.open(),
    deviceName: thisDeviceName(),
    appVersion: version,
  );
  // Payment reminders follow the book (phones only).
  if (Reminders.supported) {
    state.onBookChanged = () => Reminders.instance.refreshSoon(state);
    // Android 13+ asks once whether Nectar may show notifications.
    unawaited(
      Future<void>.delayed(const Duration(seconds: 3), () async {
        if (!state.remindersOn || state.pref('remindersAsked') == true) return;
        await Reminders.instance.askPermission();
        await state.setPref('remindersAsked', true);
        await Reminders.instance.refresh(state);
      }),
    );
  }
  // Sync as soon as the app comes back to the front, and lock after a
  // while away. Phones cover the screen in the app switcher.
  final phone = Platform.isAndroid || Platform.isIOS;
  AppLifecycleListener(
    onResume: state.resumed,
    onShow: state.resumed,
    onInactive: phone ? () => state.left(cover: true) : null,
    onHide: () => state.left(cover: phone),
  );
  // Keep the home-screen widget's numbers fresh (at most once a second).
  Timer? widgetTimer;
  state.addListener(() {
    widgetTimer?.cancel();
    widgetTimer = Timer(
      const Duration(seconds: 1),
      () => HomeScreenWidget.update(state),
    );
  });
  runApp(NectarApp(state: state));
  await state.load();
  await HomeScreenWidget.listen(state);
  // Shared from another app: opened once Nectar is open and unlocked.
  ShareIn.instance.onArrived = () => _openShared(state);
  state.addListener(() {
    if (ShareIn.instance.hasWaiting) _openShared(state);
  });
  await ShareIn.instance.start();
}

final _navigator = GlobalKey<NavigatorState>();
var _opening = false;

Future<void> _openShared(AppState state) async {
  if (_opening) return;
  final ready =
      !state.loading &&
      state.loadError == null &&
      state.book != null &&
      !state.locked;
  final context = _navigator.currentContext;
  if (!ready || context == null) return;
  final batch = ShareIn.instance.take();
  if (batch == null) return;
  _opening = true;
  try {
    await openShared(context, state, batch);
  } finally {
    _opening = false;
  }
  if (ShareIn.instance.hasWaiting) unawaited(_openShared(state));
}

/// Files dragged onto the Mac window: the same as sharing them.
class _DropFiles extends StatefulWidget {
  const _DropFiles({required this.child});
  final Widget child;

  @override
  State<_DropFiles> createState() => _DropFilesState();
}

class _DropFilesState extends State<_DropFiles> {
  bool over = false;

  @override
  Widget build(BuildContext context) => DropTarget(
    onDragEntered: (_) => setState(() => over = true),
    onDragExited: (_) => setState(() => over = false),
    onDragDone: (d) async {
      setState(() => over = false);
      final files = <SharedFile>[];
      for (final f in d.files) {
        files.add(SharedFile(f.name, await f.readAsBytes()));
      }
      ShareIn.instance.add(SharedBatch(files: files));
    },
    child: Stack(
      fit: StackFit.expand,
      children: [
        widget.child,
        if (over)
          IgnorePointer(
            child: Container(
              color: NColors.accent.withValues(alpha: 0.12),
              alignment: Alignment.center,
              child: Material(
                color: NColors.surface,
                elevation: 4,
                borderRadius: BorderRadius.circular(12),
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                  child: Text(
                    'Drop bills or a statement here',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

class NectarApp extends StatelessWidget {
  const NectarApp({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: state,
    builder: (context, _) => _app(state.book != null && state.businessMode),
  );

  Widget _app(bool business) => MaterialApp(
    navigatorKey: _navigator,
    title: 'Nectar',
    debugShowCheckedModeBanner: false,
    theme: nectarTheme(business: business),
    darkTheme: nectarTheme(business: business, dark: true),
    themeMode: switch (state.appearance) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    },
    themeAnimationDuration: const Duration(milliseconds: 280),
    builder: (context, child) {
      // Every colour in the app follows NColors.dark; when the mode flips
      // (the chosen appearance, or the Mac/phone turning dark at night),
      // repaint everything, keeping whatever is open and half-typed.
      final dark = Theme.of(context).brightness == Brightness.dark;
      if (dark != NColors.dark) {
        NColors.dark = dark;
        WidgetsBinding.instance.addPostFrameCallback((_) => _repaintAll());
      }
      // The lock and the app-switcher cover sit on top of the app rather
      // than replacing it, so whatever is open and half-typed (even a
      // dialog) is still there when you come back.
      return ListenableBuilder(
        listenable: state,
        builder: (context, _) {
          final ready = !state.loading && state.loadError == null;
          final locked = ready && state.locked;
          final covered = ready && !locked && state.covered;
          final app = Stack(
            fit: StackFit.expand,
            children: [
              ExcludeFocus(
                excluding: locked,
                child: TickerMode(
                  enabled: !locked && !covered,
                  child: Offstage(offstage: locked || covered, child: child),
                ),
              ),
              if (locked) LockScreen(state: state),
              if (covered) const _Cover(),
            ],
          );
          return Platform.isMacOS ? _DropFiles(child: app) : app;
        },
      );
    },
    home: ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        if (state.loading) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        if (state.loadError != null) {
          return Scaffold(
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text(
                  'Nectar couldn’t open your data:\n${state.loadError}\n\nYour file is untouched. A dated copy is in the backups folder next to it.',
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          );
        }
        if (state.book == null) return Welcome(state: state);
        return isNarrow(context)
            ? PhoneShell(state: state)
            : Shell(state: state);
      },
    ),
  );
}

void _repaintAll() {
  void mark(Element e) {
    e.markNeedsBuild();
    e.visitChildren(mark);
  }

  WidgetsBinding.instance.rootElement?.visitChildren(mark);
}

/// What the app switcher shows instead of your numbers.
class _Cover extends StatelessWidget {
  const _Cover();

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: NColors.ground,
    body: Center(
      child: Icon(Icons.lock_outline, size: 40, color: NColors.accent),
    ),
  );
}

import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'platform/device.dart';
import 'state/app_state.dart';
import 'state/store.dart';
import 'ui/lock_screen.dart';
import 'ui/phone_shell.dart';
import 'ui/shell.dart';
import 'ui/theme.dart';
import 'ui/welcome.dart';
import 'ui/widgets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final info = await PackageInfo.fromPlatform();
  final state = AppState(
    await FileStore.open(),
    deviceName: thisDeviceName(),
    appVersion: '${info.version} (build ${info.buildNumber})',
  );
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
    title: 'Nectar',
    debugShowCheckedModeBanner: false,
    theme: nectarTheme(business: business),
    themeAnimationDuration: const Duration(milliseconds: 280),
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
        if (state.locked) return LockScreen(state: state);
        if (state.covered) return const _Cover();
        if (state.book == null) return Welcome(state: state);
        return isNarrow(context)
            ? PhoneShell(state: state)
            : Shell(state: state);
      },
    ),
  );
}

/// What the app switcher shows instead of your numbers.
class _Cover extends StatelessWidget {
  const _Cover();

  @override
  Widget build(BuildContext context) => const Scaffold(
    backgroundColor: NColors.ground,
    body: Center(
      child: Icon(Icons.lock_outline, size: 40, color: NColors.accent),
    ),
  );
}

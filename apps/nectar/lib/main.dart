import 'dart:async';

import 'package:material_ui/material_ui.dart';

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
  final state = AppState(await FileStore.open(), deviceName: thisDeviceName());
  // Sync as soon as the app comes back to the front.
  AppLifecycleListener(onResume: state.resumed);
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
  Widget build(BuildContext context) => MaterialApp(
    title: 'Nectar',
    debugShowCheckedModeBanner: false,
    theme: nectarTheme(),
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
        if (state.book == null) return Welcome(state: state);
        return isNarrow(context)
            ? PhoneShell(state: state)
            : Shell(state: state);
      },
    ),
  );
}

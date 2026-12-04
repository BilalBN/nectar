import 'package:material_ui/material_ui.dart';

import 'state/app_state.dart';
import 'state/store.dart';
import 'ui/shell.dart';
import 'ui/theme.dart';
import 'ui/welcome.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final state = AppState(await FileStore.open());
  runApp(NectarApp(state: state));
  await state.load();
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
        if (state.book == null) return Welcome(state: state);
        return Shell(state: state);
      },
    ),
  );
}

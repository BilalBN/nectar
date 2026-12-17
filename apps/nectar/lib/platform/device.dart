import 'dart:async';
import 'dart:io';

import 'package:home_widget/home_widget.dart';
import 'package:local_auth/local_auth.dart';

import '../state/app_state.dart';
import '../ui/format.dart';

/// Android home-screen widget: shows money held and this month's spend,
/// with buttons that open quick add by voice or typing.
class HomeScreenWidget {
  static const provider = 'NectarWidgetProvider';
  static bool get supported => Platform.isAndroid;

  /// Pushes the latest numbers to the widget.
  static Future<void> update(AppState s) async {
    if (!supported || s.book == null) return;
    try {
      final l = s.ledger;
      final m = l.month(s.today.year, s.today.month);
      await HomeWidget.saveWidgetData('held', money(l.moneyHeld));
      await HomeWidget.saveWidgetData(
        'spent',
        m.limit == null
            ? '${money(m.personalSpend)} this month'
            : '${money(m.personalSpend)} of ${money(m.limit!)}',
      );
      await HomeWidget.updateWidget(androidName: provider);
    } catch (_) {
      // The widget is a nice-to-have; never let it break the app.
    }
  }

  /// Opens quick add when the app was started (or brought back) from a
  /// widget button: nectar://add?voice=1
  static Future<void> listen(AppState s) async {
    if (!supported) return;
    void handle(Uri? uri) {
      if (uri == null || uri.host != 'add') return;
      s.requestAdd(voice: uri.queryParameters['voice'] == '1');
    }

    try {
      handle(await HomeWidget.initiallyLaunchedFromHomeWidget());
      HomeWidget.widgetClicked.listen(handle);
    } catch (_) {}
  }
}

/// Fingerprint or device PIN, asked for after the app starts.
class AppLock {
  static final _auth = LocalAuthentication();

  /// False when the device has no screen lock set: nothing to ask for.
  static Future<bool> available() async {
    try {
      return await _auth.isDeviceSupported();
    } catch (_) {
      return false;
    }
  }

  static Future<bool> unlock() async {
    try {
      return await _auth.authenticate(
        localizedReason: 'Unlock Nectar',
        biometricOnly: false,
        // Leaving Nectar cancels the prompt; it mustn't follow you into
        // other apps or pop up again on its own when you come back.
        persistAcrossBackgrounding: false,
      );
    } catch (_) {
      return false;
    }
  }
}

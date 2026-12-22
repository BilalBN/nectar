// Payment reminders on the phone: a notification the day before and on the
// day of each regular payment and card bill. Rescheduled whenever Nectar
// opens or something changes, so a payment you've logged stops reminding.

import 'dart:async';
import 'dart:io';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:nectar_core/nectar_core.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../state/app_state.dart';
import 'problem_log.dart';

class Reminders {
  Reminders._();
  static final instance = Reminders._();

  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;
  Timer? _soon;

  /// Phones only.
  static bool get supported => Platform.isAndroid;

  Future<bool> _init() async {
    if (_ready) return true;
    if (!supported) return false;
    tzdata.initializeTimeZones();
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_stat_nectar'),
      ),
    );
    _ready = true;
    return true;
  }

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();

  /// Asks Android for permission to show notifications (Android 13+).
  Future<bool> askPermission() async {
    if (!await _init()) return false;
    return await _android?.requestNotificationsPermission() ?? false;
  }

  /// Whether notifications are allowed for Nectar.
  Future<bool> allowed() async {
    if (!await _init()) return false;
    return await _android?.areNotificationsEnabled() ?? false;
  }

  /// Soon (changes come in bursts): reschedule everything.
  void refreshSoon(AppState s) {
    if (!supported) return;
    _soon?.cancel();
    _soon = Timer(const Duration(seconds: 3), () => unawaited(refresh(s)));
  }

  /// Cancels the pending reminders and sets them again from what's due.
  /// How many were set.
  Future<int> refresh(AppState s) async {
    try {
      if (!await _init()) return 0;
      await _plugin.cancelAllPendingNotifications();
      if (!s.remindersOn || s.book == null) return 0;
      const details = NotificationDetails(
        android: AndroidNotificationDetails(
          'payments',
          'Payment reminders',
          channelDescription:
              'The day before and on the day of regular payments and card '
              'bills.',
          importance: Importance.high,
          priority: Priority.high,
        ),
      );
      final list = paymentReminders(s.book!, s.clock());
      for (final r in list) {
        await _plugin.zonedSchedule(
          id: r.id,
          title: r.title,
          body: r.body,
          scheduledDate: tz.TZDateTime.from(r.at, tz.UTC),
          notificationDetails: details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        );
      }
      return list.length;
    } catch (e, st) {
      ProblemLog.instance.note('Reminders', e, st);
      return 0;
    }
  }
}

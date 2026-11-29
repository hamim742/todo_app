import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../models/models.dart';

/// Schedules one OS-level alarm per pending task. They fire even when the app is closed.
class NotificationService {
  NotificationService._();
  static final instance = NotificationService._();

  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;

  // iOS keeps only the 64 soonest pending notifications.
  static const _maxScheduled = 60;

  Future<void> init() async {
    if (kIsWeb || _ready) return;
    tzdata.initializeTimeZones();
    try {
      final name = (await FlutterTimezone.getLocalTimezone()).identifier;
      tz.setLocalLocation(tz.getLocation(name));
    } catch (_) {
      // falls back to UTC; times are still absolute instants so alarms stay correct
    }
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestSoundPermission: false,
          requestBadgePermission: false,
        ),
      ),
    );
    _ready = true;
  }

  bool get isReady => _ready;

  /// Android only; values are null where the OS doesn't expose them (iOS, web, tests).
  Future<({bool? notifications, bool? exactAlarms})> permissionStatus() async {
    if (!_ready || kIsWeb || !Platform.isAndroid) return (notifications: null, exactAlarms: null);
    final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    return (notifications: await android?.areNotificationsEnabled(), exactAlarms: await android?.canScheduleExactNotifications());
  }

  /// Rings a one-off alarm shortly, so the user can check sound, permissions and lock-screen behaviour.
  Future<bool> scheduleTest({int seconds = 5}) async {
    if (!_ready) return false;
    final at = tz.TZDateTime.now(tz.local).add(Duration(seconds: seconds));
    Future<void> go(AndroidScheduleMode mode) => _plugin.zonedSchedule(
          id: 2147483000,
          title: '⏰ Test alarm',
          body: 'Alarms are working on this device.',
          scheduledDate: at,
          notificationDetails: _details,
          androidScheduleMode: mode,
        );
    try {
      await go(AndroidScheduleMode.exactAllowWhileIdle);
    } catch (_) {
      await go(AndroidScheduleMode.inexactAllowWhileIdle);
    }
    return true;
  }

  Future<void> requestPermissions() async {
    if (!_ready) return;
    if (Platform.isAndroid) {
      final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      await android?.requestNotificationsPermission();
      await android?.requestExactAlarmsPermission();
    } else if (Platform.isIOS) {
      await _plugin
          .resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>()
          ?.requestPermissions(alert: true, badge: true, sound: true);
    }
  }

  int _idFor(Task t) => t.id.hashCode & 0x7fffffff;

  NotificationDetails get _details => NotificationDetails(
        android: AndroidNotificationDetails(
          'task_alarm',
          'Task alarms',
          channelDescription: 'Rings when a task is due',
          importance: Importance.max,
          priority: Priority.max,
          category: AndroidNotificationCategory.alarm,
          audioAttributesUsage: AudioAttributesUsage.alarm,
          enableVibration: true,
          playSound: true,
          // FLAG_INSISTENT: keep sounding until the user reacts, like an alarm clock
          additionalFlags: Int32List.fromList(<int>[4]),
        ),
        iOS: const DarwinNotificationDetails(
          presentAlert: true,
          presentSound: true,
          interruptionLevel: InterruptionLevel.timeSensitive,
        ),
      );

  /// Replace every scheduled alarm with the current set of pending tasks.
  Future<void> syncReminders(Iterable<Task> tasks) async {
    if (!_ready) return;
    await _plugin.cancelAll();
    final now = DateTime.now();
    final upcoming = tasks.where((t) => !t.completed && t.ringAt.isAfter(now)).toList()
      ..sort((a, b) => a.ringAt.compareTo(b.ringAt));

    for (final t in upcoming.take(_maxScheduled)) {
      try {
        await _plugin.zonedSchedule(
          id: _idFor(t),
          title: '⏰ ${t.title}',
          body: t.remindBefore == 0 ? 'It\'s time!' : 'Starts in ${t.remindBefore} min',
          scheduledDate: tz.TZDateTime.from(t.ringAt, tz.local),
          notificationDetails: _details,
          androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        );
      } catch (e) {
        // Exact-alarm permission denied: fall back to an approximate alarm.
        await _plugin.zonedSchedule(
          id: _idFor(t),
          title: '⏰ ${t.title}',
          body: t.remindBefore == 0 ? 'It\'s time!' : 'Starts in ${t.remindBefore} min',
          scheduledDate: tz.TZDateTime.from(t.ringAt, tz.local),
          notificationDetails: _details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        );
      }
    }
  }

  Future<void> cancelAll() async {
    if (_ready) await _plugin.cancelAll();
  }
}

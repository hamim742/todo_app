import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../config.dart';
import '../models/models.dart';
import 'planning.dart';
import 'snooze.dart';
import '../l10n/lang.dart';

const _channelId = 'task_alarm';
const _planningChannelId = 'planning';

/// The "Test my alarm" notification (Settings → Alarm reliability). Its id sits above every task / planning id.
const kTestAlarmId = 2147483000;
const kTestAlarmPayload = 'ghonta:test-alarm';

/// SharedPreferences: when the pending test alarm rings (ms since epoch), and whether it was tapped.
const kAlarmTestAtKey = 'alarmTestAt';
const kAlarmTestTappedKey = 'alarmTestTapped';

/// Task alarm ids stay below [kPlanningIdBase], so they can never collide with the planning notifications.
int notificationIdFor(String taskId) =>
    (taskId.hashCode & 0x7fffffff) % kPlanningIdBase;

InitializationSettings _initSettings() => InitializationSettings(
  android: const AndroidInitializationSettings('@mipmap/ic_launcher'),
  iOS: DarwinInitializationSettings(
    requestAlertPermission: false,
    requestSoundPermission: false,
    requestBadgePermission: false,
    // one category per snooze length so the iOS action labels follow the user's setting
    notificationCategories: [
      for (final len in snoozeLengthOptions)
        DarwinNotificationCategory(
          'task_alarm_$len',
          actions: [
            DarwinNotificationAction.plain(
              snoozeActionId(len),
              snoozeActionLabel(len),
            ),
            DarwinNotificationAction.plain(
              snoozeActionId(60),
              snoozeActionLabel(60),
            ),
          ],
        ),
    ],
  ),
);

/// "Snooze 10 min" / "১০ মিনিট স্নুজ" — the label of a snooze button on an alarm.
String snoozeActionLabel(int minutes) =>
    tr('Snooze ${snoozeLabel(minutes)}', '${snoozeLabel(minutes)} স্নুজ');

/// The alarm body text for a task (also used for the snooze payload).
String alarmBody(Task t, DateTime now) => t.isSnoozed(now)
    ? tr('Snoozed reminder', 'স্নুজ করা রিমাইন্ডার')
    : (t.remindBefore == 0
          ? tr('It\'s time!', 'সময় হয়েছে!')
          : tr(
              'Starts in ${t.remindBefore} min',
              '${n(t.remindBefore)} মিনিট পরে শুরু',
            ));

/// Alarm look & feel. Android gets two snooze actions that work with the app closed.
NotificationDetails alarmDetails(
  int snoozeMinutes, {
  bool withActions = true,
}) => NotificationDetails(
  android: _androidAlarmDetails(snoozeMinutes, withActions),
  iOS: DarwinNotificationDetails(
    presentAlert: true,
    presentSound: true,
    interruptionLevel: InterruptionLevel.timeSensitive,
    categoryIdentifier:
        withActions && snoozeLengthOptions.contains(snoozeMinutes)
        ? 'task_alarm_$snoozeMinutes'
        : null,
  ),
);

/// "Plan tomorrow" nudges: a normal reminder-style notification — NOT the insistent alarm channel.
NotificationDetails planningDetails() => NotificationDetails(
  android: AndroidNotificationDetails(
    _planningChannelId,
    tr('Daily planning', 'প্রতিদিনের পরিকল্পনা'),
    channelDescription: tr(
      'A nudge to add tomorrow’s tasks',
      'আগামীকালের কাজ যোগ করার রিমাইন্ডার',
    ),
    importance: Importance.defaultImportance,
    priority: Priority.defaultPriority,
    category: AndroidNotificationCategory.reminder,
    playSound: true,
    enableVibration: false,
  ),
  iOS: DarwinNotificationDetails(presentAlert: true, presentSound: true),
);

AndroidNotificationDetails _androidAlarmDetails(
  int snoozeMinutes,
  bool withActions,
) => AndroidNotificationDetails(
  _channelId,
  tr('Task alarms', 'কাজের অ্যালার্ম'),
  channelDescription: tr('Rings when a task is due', 'কাজের সময় হলে বাজে'),
  importance: Importance.max,
  priority: Priority.max,
  category: AndroidNotificationCategory.alarm,
  audioAttributesUsage: AudioAttributesUsage.alarm,
  enableVibration: true,
  playSound: true,
  // FLAG_INSISTENT: keep sounding until the user reacts, like an alarm clock
  additionalFlags: Int32List.fromList(<int>[4]),
  actions: withActions
      ? [
          AndroidNotificationAction(
            snoozeActionId(snoozeMinutes),
            snoozeActionLabel(snoozeMinutes),
          ),
          AndroidNotificationAction(snoozeActionId(60), snoozeActionLabel(60)),
        ]
      : null,
);

Future<void> _scheduleAt(
  FlutterLocalNotificationsPlugin plugin, {
  required int id,
  required String title,
  required String body,
  required tz.TZDateTime at,
  required NotificationDetails details,
  String? payload,
}) async {
  Future<void> go(AndroidScheduleMode mode) => plugin.zonedSchedule(
    id: id,
    title: title,
    body: body,
    scheduledDate: at,
    notificationDetails: details,
    androidScheduleMode: mode,
    payload: payload,
  );
  try {
    await go(AndroidScheduleMode.exactAllowWhileIdle);
  } catch (_) {
    // Exact-alarm permission denied: fall back to an approximate alarm.
    await go(AndroidScheduleMode.inexactAllowWhileIdle);
  }
}

/// Handles a "Snooze …" notification action. Runs in the main isolate while the app is alive and
/// in a background isolate when it is closed — so it must not depend on any app state.
/// Returns the task id it snoozed (null if the response was not a snooze action).
Future<String?> handleSnoozeResponse(
  NotificationResponse r, {
  FlutterLocalNotificationsPlugin? plugin,
}) async {
  final req = parseSnoozeResponse(actionId: r.actionId, payload: r.payload);
  if (req == null) return null;

  final prefs = await SharedPreferences.getInstance();
  var p = plugin;
  if (p == null) {
    // background isolate: bring up what scheduling needs (and the user's UI language for the texts)
    appLang.value = parseAppLang(prefs.getString(kUiLangPrefKey));
    try {
      tzdata.initializeTimeZones();
    } catch (_) {}
    p = FlutterLocalNotificationsPlugin();
    await p.initialize(settings: _initSettings());
  }

  final until = DateTime.now().add(Duration(minutes: req.minutes));
  final map = await loadSnoozes(prefs);
  map.prune(DateTime.now());
  map.set(req.taskId, until);
  await saveSnoozes(prefs, map);

  final length = prefs.getInt(kSnoozeMinutesKey) ?? defaultSnoozeMinutes;
  await _scheduleAt(
    p,
    id: r.id ?? notificationIdFor(req.taskId),
    title: '⏰ ${req.title.replaceFirst('⏰ ', '')}',
    body: tr('Snoozed reminder', 'স্নুজ করা রিমাইন্ডার'),
    // absolute instant, so the device timezone does not matter in the background isolate
    at: tz.TZDateTime.now(tz.UTC).add(Duration(minutes: req.minutes)),
    details: alarmDetails(length),
    payload: snoozePayload(
      taskId: req.taskId,
      title: req.title,
      body: req.body,
    ),
  );

  // best effort: tell the server so other devices stop/rearm too. The local alarm stands either way.
  final token = prefs.getString('token');
  if (token != null) {
    try {
      await http
          .post(
            Uri.parse('$apiUrl/tasks/${req.taskId}/snooze'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
            body: '{"minutes":${req.minutes}}',
          )
          .timeout(const Duration(seconds: 8));
    } catch (_) {}
  }
  return req.taskId;
}

/// Entry point for notification actions when the app process is not in the foreground.
@pragma('vm:entry-point')
void notificationActionBackground(NotificationResponse response) {
  handleSnoozeResponse(response);
}

/// Schedules one OS-level alarm per pending task. They fire even when the app is closed.
class NotificationService {
  NotificationService._();
  static final instance = NotificationService._();

  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;

  /// Called (main isolate) after a snooze action was handled, so the UI can pick the change up.
  void Function(String taskId)? onSnoozed;

  /// Called when the user taps a "plan tomorrow" notification while the app is alive.
  void Function()? onPlanTapped;

  bool _launchedForPlan = false;

  /// True once if the app was cold-started by tapping a planning notification (then it resets).
  bool takeLaunchedForPlan() {
    final v = _launchedForPlan;
    _launchedForPlan = false;
    return v;
  }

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
      settings: _initSettings(),
      onDidReceiveNotificationResponse: _onResponse,
      onDidReceiveBackgroundNotificationResponse: notificationActionBackground,
    );
    _ready = true;
    try {
      final d = await _plugin.getNotificationAppLaunchDetails();
      final r = d?.notificationResponse;
      _launchedForPlan =
          d?.didNotificationLaunchApp == true &&
          isPlanTap(payload: r?.payload, actionId: r?.actionId);
      if (d?.didNotificationLaunchApp == true &&
          r?.payload == kTestAlarmPayload) {
        await _markTestTapped(); // the app was opened by tapping the test alarm
      }
    } catch (_) {}
  }

  Future<void> _onResponse(NotificationResponse r) async {
    if (r.payload == kTestAlarmPayload) {
      await _markTestTapped();
      onTestTapped?.call();
      return;
    }
    if (isPlanTap(payload: r.payload, actionId: r.actionId)) {
      onPlanTapped?.call();
      return;
    }
    final id = await handleSnoozeResponse(r, plugin: _plugin);
    if (id != null) onSnoozed?.call(id);
  }

  Future<void> _markTestTapped() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(kAlarmTestTappedKey, true);
  }

  bool get isReady => _ready;

  /// Tests replace what the OS reports / what asking for permission does.
  @visibleForTesting
  Future<({bool? notifications, bool? exactAlarms})> Function()?
  permissionStatusOverride;
  @visibleForTesting
  Future<void> Function()? requestPermissionsOverride;

  /// Android only; values are null where the OS doesn't expose them (iOS, web, tests).
  Future<({bool? notifications, bool? exactAlarms})> permissionStatus() async {
    final fake = permissionStatusOverride;
    if (fake != null) return fake();
    if (!_ready || kIsWeb || !Platform.isAndroid) {
      return (notifications: null, exactAlarms: null);
    }
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    return (
      notifications: await android?.areNotificationsEnabled(),
      exactAlarms: await android?.canScheduleExactNotifications(),
    );
  }

  /// Rings a one-off alarm shortly, so the user can check sound, permissions and lock-screen behaviour.
  Future<bool> scheduleTest({int seconds = 5}) async =>
      await scheduleTestAlarm(after: Duration(seconds: seconds)) != null;

  /// "Test my alarm": the same alarm look, channel and scheduling as a task reminder, ringing after [after].
  /// Returns when it will ring (null when alarms aren't available here). The time is remembered, so a sync that
  /// replaces all notifications (see [syncReminders]) puts the test back.
  Future<DateTime?> scheduleTestAlarm({
    Duration after = const Duration(minutes: 1),
  }) async {
    if (!_ready) return null;
    final at = DateTime.now().add(after);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(kAlarmTestAtKey, at.millisecondsSinceEpoch);
    await prefs.remove(kAlarmTestTappedKey);
    await _scheduleTest(at);
    return at;
  }

  Future<void> _scheduleTest(DateTime at) => _scheduleAt(
    _plugin,
    id: kTestAlarmId,
    title: tr('⏰ Test alarm', '⏰ টেস্ট অ্যালার্ম'),
    body: tr(
      'Alarms are working on this device.',
      'এই ডিভাইসে অ্যালার্ম ঠিকমতো কাজ করছে।',
    ),
    at: tz.TZDateTime.from(at, tz.local),
    details: alarmDetails(defaultSnoozeMinutes, withActions: false),
    payload: kTestAlarmPayload,
  );

  Future<void> cancelTestAlarm() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(kAlarmTestAtKey);
    await prefs.remove(kAlarmTestTappedKey);
    if (_ready) await _plugin.cancel(id: kTestAlarmId);
  }

  /// True when the test notification is on screen right now (it stays until the user reacts).
  Future<bool> testAlarmShown() async {
    if (!_ready) return false;
    try {
      final shown = await _plugin.getActiveNotifications();
      return shown.any((n) => n.id == kTestAlarmId);
    } catch (_) {
      return false;
    }
  }

  /// Called when the user taps the test notification while the app is alive.
  void Function()? onTestTapped;

  Future<void> requestPermissions() async {
    final fake = requestPermissionsOverride;
    if (fake != null) return fake();
    if (!_ready) return;
    if (Platform.isAndroid) {
      final android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      await android?.requestNotificationsPermission();
      await android?.requestExactAlarmsPermission();
    } else if (Platform.isIOS) {
      await _plugin
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >()
          ?.requestPermissions(alert: true, badge: true, sound: true);
    }
  }

  /// Replace every scheduled notification: one alarm per pending task, plus the "plan tomorrow" nudges in [planning]
  /// (they are re-scheduled in the same pass, because `cancelAll` clears everything).
  /// [Task.ringAt] already reflects any snooze (server value merged with the local one).
  Future<void> syncReminders(
    Iterable<Task> tasks, {
    int snoozeMinutes = defaultSnoozeMinutes,
    List<PlannedNotification> planning = const [],
  }) async {
    if (!_ready) return;
    await _plugin.cancelAll();
    final now = DateTime.now();
    // a "Test my alarm" that is still waiting must survive this clean-up
    final testAtMs = (await SharedPreferences.getInstance()).getInt(
      kAlarmTestAtKey,
    );
    if (testAtMs != null) {
      final testAt = DateTime.fromMillisecondsSinceEpoch(testAtMs);
      if (testAt.isAfter(now)) await _scheduleTest(testAt);
    }
    final upcoming =
        tasks.where((t) => !t.completed && t.ringAt.isAfter(now)).toList()
          ..sort((a, b) => a.ringAt.compareTo(b.ringAt));

    for (final n in planning) {
      await _scheduleAt(
        _plugin,
        id: n.id,
        title: n.title,
        body: n.body,
        at: tz.TZDateTime.from(n.at, tz.local),
        details: planningDetails(),
        payload: kPlanPayload,
      );
    }

    // iOS keeps only the 64 soonest pending notifications: leave room for the planning ones
    final room = (_maxScheduled + 4 - planning.length).clamp(20, _maxScheduled);
    for (final t in upcoming.take(room)) {
      final body = alarmBody(t, now);
      await _scheduleAt(
        _plugin,
        id: notificationIdFor(t.id),
        title: '⏰ ${t.title}',
        body: body,
        at: tz.TZDateTime.from(t.ringAt, tz.local),
        details: alarmDetails(snoozeMinutes),
        payload: snoozePayload(taskId: t.id, title: t.title, body: body),
      );
    }
  }

  Future<void> cancelAll() async {
    if (_ready) await _plugin.cancelAll();
  }
}

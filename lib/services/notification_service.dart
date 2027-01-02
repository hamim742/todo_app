import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../config.dart';
import '../models/models.dart';
import '../utils/dates.dart';
import '../utils/prayer_alarms.dart';
import '../utils/prayer_anchor.dart';
import '../utils/ramadan.dart';
import '../utils/repeat.dart';
import 'planning.dart';
import 'snooze.dart';
import 'weekly_nudge.dart';
import '../l10n/lang.dart';

const _channelId = 'task_alarm';

/// The phone's own "default alarm tone" setting: it follows whatever the user picked for the clock app.
const kSystemAlarmSound = 'content://settings/system/alarm_alert';
const kAlarmSoundKey = 'alarmSound';
const kAlarmSoundNameKey = 'alarmSoundName';
const kAlarmVibrateKey = 'alarmVibrate';

/// How every alarm sounds on this phone (Settings → Alarm tone / Vibration).
typedef AlarmSoundSettings = ({String? uri, String? name, bool vibrate});

/// Set from the saved preferences at start, on every change, and in the background isolate.
AlarmSoundSettings alarmSound = (uri: null, name: null, vibrate: true);

AlarmSoundSettings readAlarmSound(SharedPreferences p) => (
  uri: p.getString(kAlarmSoundKey),
  name: p.getString(kAlarmSoundNameKey),
  vibrate: p.getBool(kAlarmVibrateKey) ?? true,
);

/// Android fixes a channel's sound and vibration when it is created, so each combination has its own channel.
String alarmChannelId([AlarmSoundSettings? s]) {
  final v = s ?? alarmSound;
  var hash = 0x811c9dc5;
  for (final c in (v.uri ?? '').codeUnits) {
    hash = ((hash ^ c) * 0x01000193) & 0xffffffff;
  }
  final tone = v.uri == null ? 'default' : hash.toRadixString(16);
  return '${_channelId}_${tone}_${v.vibrate ? 'vib' : 'still'}';
}

const _planningChannelId = 'planning';
const _ramadanChannelId = 'ramadan';
const _weeklyChannelId = 'weekly_report';

/// The "Test my alarm" notification (Settings → Alarm reliability). Its id sits above every task / planning id.
const kTestAlarmId = 2147483000;
const kTestAlarmPayload = 'shomoymoto:test-alarm';

/// SharedPreferences: when the pending test alarm rings (ms since epoch), and whether it was tapped.
const kAlarmTestAtKey = 'alarmTestAt';
const kAlarmTestTappedKey = 'alarmTestTapped';

/// Task alarm ids stay below [kPlanningIdBase], so they can never collide with the planning notifications.
int notificationIdFor(String taskId) =>
    (taskId.hashCode & 0x7fffffff) % kPlanningIdBase;

/// The second ring of a task that has an early reminder: at the due time itself.
int dueNotificationIdFor(String taskId) => notificationIdFor('$taskId@due');

/// The follow-up ring after the due time ("10 min past the start — have you started?").
int afterNotificationIdFor(String taskId) => notificationIdFor('$taskId@after');

/// Every notification id one task occurrence can use: early / snoozed, due, follow-up.
List<int> taskNotificationIds(String taskId) => [
  notificationIdFor(taskId),
  dueNotificationIdFor(taskId),
  afterNotificationIdFor(taskId),
];

/// "10 min" / "১০ মিনিট", "1 hour" / "১ ঘণ্টা", "1 h 30 min" / "১ ঘণ্টা ৩০ মিনিট".
String spanLabel(int minutes) {
  final h = minutes ~/ 60, m = minutes % 60;
  if (h == 0) return tr('$m min', '${n(m)} মিনিট');
  if (m == 0) {
    return tr(h == 1 ? '1 hour' : '$h hours', '${n(h)} ঘণ্টা');
  }
  return tr('$h h $m min', '${n(h)} ঘণ্টা ${n(m)} মিনিট');
}

/// Early ring: "Starts at 7:00 PM — in 10 min" / "সন্ধ্যা ৭:০০-এ শুরু — আর ১০ মিনিট বাকি";
/// rung the day before: "Starts tomorrow at 7:00 PM" / "আগামীকাল সন্ধ্যা ৭:০০-এ শুরু".
String earlyAlarmText(DateTime due, int remindBefore) {
  final at = due.subtract(Duration(minutes: remindBefore));
  final time = timeLabel(due);
  final days = DateTime.utc(
    due.year,
    due.month,
    due.day,
  ).difference(DateTime.utc(at.year, at.month, at.day)).inDays;
  if (days == 1) {
    return tr('Starts tomorrow at $time', 'আগামীকাল $time-এ শুরু');
  }
  if (days > 1) {
    final day = shortDate(due);
    return tr('Starts $day at $time', '$day, $time-এ শুরু');
  }
  final left = spanLabel(remindBefore);
  return tr('Starts at $time — in $left', '$time-এ শুরু — আর $left বাকি');
}

/// The ring at the time itself.
String dueAlarmText() =>
    tr('It\'s time — you can start now', 'এখন সময় — কাজটা শুরু করতে পারেন');

/// Follow-up ring [remindAfter] minutes after the time, while the task is still pending.
String followUpAlarmText(int remindAfter) => tr(
  '${spanLabel(remindAfter)} past the start — have you started?',
  '${spanLabel(remindAfter)} পেরিয়ে গেছে — কাজটা শুরু করেছেন?',
);

/// Small status-bar icon: a white bell silhouette (Android draws a coloured launcher icon as a white square).
const kNotificationIcon = '@drawable/ic_stat_notify';

enum AlarmKind { early, due, followUp, snoozed }

/// One alarm the phone should ring. [occurrence] is when that task (or that repeat of it) is due.
class PlannedAlarm {
  const PlannedAlarm({
    required this.id,
    required this.task,
    required this.at,
    required this.kind,
    required this.occurrence,
  });
  final int id;
  final Task task;
  final DateTime at;
  final AlarmKind kind;
  final DateTime occurrence;

  String body() => switch (kind) {
    AlarmKind.snoozed => tr('Snoozed reminder', 'স্নুজ করা রিমাইন্ডার'),
    AlarmKind.due => dueAlarmText(),
    AlarmKind.early => earlyAlarmText(occurrence, task.remindBefore),
    AlarmKind.followUp => followUpAlarmText(task.remindAfter),
  };
}

/// Same title + same repeat rule = one repeating series (the server creates each next occurrence as a new task).
String repeatSeriesKey(Task t) =>
    '${t.title.trim().toLowerCase()}|${t.repeat}|${t.repeatDays.join(',')}|${t.goalId ?? ''}';

/// Every alarm for [tasks], soonest first:
/// * a task with an early reminder rings twice — "starts at 7:00 — in N min" and again at the due time;
/// * a task with a follow-up ([Task.remindAfter]) rings once more N minutes after its time ("have you started?");
/// * a snoozed task rings at the snooze time (and still at the due time if that is later);
/// * a repeating series also rings for its next few occurrences, so a daily medicine reminder keeps ringing even if
///   yesterday's was never ticked off and the app was not opened.
List<PlannedAlarm> planTaskAlarms(Iterable<Task> tasks, DateTime now) {
  final out = <PlannedAlarm>[];
  void rings(Task t, DateTime due, String key, {DateTime? snoozedUntil}) {
    if (snoozedUntil != null) {
      out.add(
        PlannedAlarm(
          id: notificationIdFor(key),
          task: t,
          at: snoozedUntil,
          kind: AlarmKind.snoozed,
          occurrence: due,
        ),
      );
      if (due.isAfter(snoozedUntil)) {
        out.add(
          PlannedAlarm(
            id: dueNotificationIdFor(key),
            task: t,
            at: due,
            kind: AlarmKind.due,
            occurrence: due,
          ),
        );
      }
      return;
    }
    if (t.remindBefore > 0) {
      final early = due.subtract(Duration(minutes: t.remindBefore));
      if (early.isAfter(now)) {
        out.add(
          PlannedAlarm(
            id: notificationIdFor(key),
            task: t,
            at: early,
            kind: AlarmKind.early,
            occurrence: due,
          ),
        );
      }
      if (due.isAfter(now)) {
        out.add(
          PlannedAlarm(
            id: dueNotificationIdFor(key),
            task: t,
            at: due,
            kind: AlarmKind.due,
            occurrence: due,
          ),
        );
      }
    } else if (due.isAfter(now)) {
      out.add(
        PlannedAlarm(
          id: notificationIdFor(key),
          task: t,
          at: due,
          kind: AlarmKind.due,
          occurrence: due,
        ),
      );
    }
    if (t.remindAfter > 0) {
      final after = due.add(Duration(minutes: t.remindAfter));
      if (after.isAfter(now)) {
        out.add(
          PlannedAlarm(
            id: afterNotificationIdFor(key),
            task: t,
            at: after,
            kind: AlarmKind.followUp,
            occurrence: due,
          ),
        );
      }
    }
  }

  final pending = tasks.where((t) => !t.completed).toList();
  final heads = <String, Task>{};
  for (final t in pending) {
    rings(
      t,
      t.dueAt,
      t.id,
      snoozedUntil: t.isSnoozed(now) ? t.snoozedUntil : null,
    );
    if (t.repeat == 'none') continue;
    final k = repeatSeriesKey(t);
    final h = heads[k];
    if (h == null || t.dueAt.isAfter(h.dueAt)) heads[k] = t;
  }
  for (final h in heads.values) {
    final next = upcomingOccurrences(
      h.dueAt,
      h.repeat,
      now,
      days: h.repeatDays,
      monthDay: h.repeatMonthDay,
      // Android has no 64-alarm cap, so a repeating task keeps ringing for ~a month even if the app stays closed
      count: (!kIsWeb && Platform.isAndroid) ? 30 : 3,
      within: Duration(days: (!kIsWeb && Platform.isAndroid) ? 30 : 8),
    );
    for (var i = 0; i < next.length; i++) {
      // a prayer-anchored repeat follows the prayer, which moves a little every day
      rings(h, realignToAnchor(next[i], h.anchor), '${h.id}#${i + 1}');
    }
  }
  out.sort((a, b) => a.at.compareTo(b.at));
  return out;
}

InitializationSettings _initSettings() => InitializationSettings(
  android: const AndroidInitializationSettings(kNotificationIcon),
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
            DarwinNotificationAction.plain(doneActionId, doneActionLabel()),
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

/// "Done" / "হয়ে গেছে" — ticks the task off right from the alarm.
String doneActionLabel() => tr('Done', 'হয়ে গেছে');

/// The alarm body text for a task (also used for the snooze payload).
String alarmBody(Task t, DateTime now) => t.isSnoozed(now)
    ? tr('Snoozed reminder', 'স্নুজ করা রিমাইন্ডার')
    : (t.remindBefore == 0 || !t.dueAt.isAfter(now)
          ? dueAlarmText()
          : earlyAlarmText(t.dueAt, t.remindBefore));

/// Alarm look & feel. Android gets two snooze actions that work with the app closed.
/// Which alarms open full screen (clock-style, over the lock screen).
enum FullScreenMode { off, important, all }

FullScreenMode parseFullScreenMode(String? s) => FullScreenMode.values
    .firstWhere((m) => m.name == s, orElse: () => FullScreenMode.all);

/// Whether [t]'s alarm is full-screen under [mode]: "important" means high-priority tasks.
bool isFullScreenFor(Task t, FullScreenMode mode) =>
    mode == FullScreenMode.all ||
    (mode == FullScreenMode.important && t.priority == 'high');

NotificationDetails alarmDetails(
  int snoozeMinutes, {
  bool withActions = true,
  bool fullScreen = false,
}) => NotificationDetails(
  android: _androidAlarmDetails(snoozeMinutes, withActions, fullScreen),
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
    tr('Daily planning', 'প্রতিদিনের প্ল্যান'),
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

/// The Friday "weekly report is ready" note: a normal, quiet-ish notification.
NotificationDetails weeklyReportDetails() => NotificationDetails(
  android: AndroidNotificationDetails(
    _weeklyChannelId,
    tr('Weekly report', 'সাপ্তাহিক রিপোর্ট'),
    channelDescription: tr(
      'Friday evening: your week in numbers',
      'শুক্রবার সন্ধ্যায়: আপনার সপ্তাহের হিসাব',
    ),
    importance: Importance.defaultImportance,
    priority: Priority.defaultPriority,
    playSound: true,
    enableVibration: false,
  ),
  iOS: const DarwinNotificationDetails(presentAlert: true, presentSound: true),
);

/// Iftar reminders: heads-up with sound, but not insistent like the alarm channel.
NotificationDetails ramadanDetails() => NotificationDetails(
  android: AndroidNotificationDetails(
    alarmSound.vibrate ? _ramadanChannelId : '${_ramadanChannelId}_still',
    tr('Ramadan', 'রমজান'),
    channelDescription: tr('Iftar reminders', 'ইফতারের রিমাইন্ডার'),
    importance: Importance.high,
    priority: Priority.high,
    category: AndroidNotificationCategory.reminder,
    playSound: true,
    enableVibration: alarmSound.vibrate,
  ),
  iOS: const DarwinNotificationDetails(presentAlert: true, presentSound: true),
);

AndroidNotificationDetails _androidAlarmDetails(
  int snoozeMinutes,
  bool withActions, [
  bool fullScreen = false,
]) => AndroidNotificationDetails(
  alarmChannelId(),
  tr('Task alarms', 'কাজের অ্যালার্ম'),
  channelDescription: tr('Rings when a task is due', 'কাজের সময় হলে বাজে'),
  importance: Importance.max,
  priority: Priority.max,
  category: AndroidNotificationCategory.alarm,
  audioAttributesUsage: AudioAttributesUsage.alarm,
  enableVibration: alarmSound.vibrate,
  sound: UriAndroidNotificationSound(alarmSound.uri ?? kSystemAlarmSound),
  playSound: true,
  // FLAG_INSISTENT: keep sounding until the user reacts, like an alarm clock
  additionalFlags: Int32List.fromList(<int>[4]),
  // clock-style: on a locked phone the system opens the app's alarm screen (see MainActivity)
  fullScreenIntent: fullScreen,
  actions: withActions
      ? [
          AndroidNotificationAction(doneActionId, doneActionLabel()),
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
  // never schedule into the past (the plugin throws) — an alarm due within the next second rings 2 s from now
  final floor = tz.TZDateTime.now(tz.local).add(const Duration(seconds: 2));
  if (at.isBefore(floor)) {
    if (at.isBefore(floor.subtract(const Duration(minutes: 1)))) return;
    at = floor;
  }
  try {
    await go(AndroidScheduleMode.exactAllowWhileIdle);
  } on PlatformException {
    // Exact-alarm permission denied: fall back to an approximate alarm.
    try {
      await go(AndroidScheduleMode.inexactAllowWhileIdle);
    } catch (e) {
      debugPrint('schedule failed ($id): $e');
    }
  } catch (e) {
    debugPrint('schedule failed ($id): $e');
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
    appLang.value = parseAppLang(
      prefs.getString(kUiLangPrefKey) ?? prefs.getString(kUiLangAutoPrefKey),
    );
    try {
      tzdata.initializeTimeZones();
    } catch (_) {}
    p = FlutterLocalNotificationsPlugin();
    await p.initialize(settings: _initSettings());
    alarmSound = readAlarmSound(prefs);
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
    details: alarmDetails(length, fullScreen: req.fullScreen),
    payload: snoozePayload(
      taskId: req.taskId,
      title: req.title,
      body: req.body,
      fullScreen: req.fullScreen,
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
  if (parseDoneResponse(
        actionId: response.actionId,
        payload: response.payload,
      ) !=
      null) {
    handleDoneResponse(response);
  } else {
    handleSnoozeResponse(response);
  }
}

/// Handles a "Done" action: remembers the task for the app (it ticks it off and syncs on its next run) and silences
/// the rest of this occurrence. The next occurrences of a repeating task keep ringing. Returns the task id.
Future<String?> handleDoneResponse(
  NotificationResponse r, {
  FlutterLocalNotificationsPlugin? plugin,
}) async {
  final taskId = parseDoneResponse(actionId: r.actionId, payload: r.payload);
  if (taskId == null) return null;
  final prefs = await SharedPreferences.getInstance();
  await addPendingDone(prefs, taskId);
  var p = plugin;
  if (p == null) {
    p = FlutterLocalNotificationsPlugin();
    await p.initialize(settings: _initSettings());
  }
  try {
    if (r.id != null) await p.cancel(id: r.id!);
    // whichever of the three rang, none of them should ring for this occurrence any more
    for (final id in taskNotificationIds(taskId)) {
      await p.cancel(id: id);
    }
  } catch (_) {}
  return taskId;
}

/// Schedules one OS-level alarm per pending task. They fire even when the app is closed.
class NotificationService {
  NotificationService._();
  static final instance = NotificationService._();

  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;

  /// Called (main isolate) after a snooze action was handled, so the UI can pick the change up.
  void Function(String taskId)? onSnoozed;

  /// Called (main isolate) after a "Done" action was recorded; the app ticks the task off.
  void Function(String taskId)? onDone;

  /// Called when the user taps a "plan tomorrow" notification while the app is alive.
  void Function()? onPlanTapped;

  /// Called when the user taps the Friday "weekly report" notification while the app is alive.
  void Function()? onWeeklyReportTapped;

  bool _launchedForWeekly = false;

  /// True once if the app was cold-started from the weekly-report notification.
  bool takeLaunchedForWeeklyReport() {
    final v = _launchedForWeekly;
    _launchedForWeekly = false;
    return v;
  }

  /// A full-screen alarm went off (or was tapped) while the app is alive: show the alarm screen.
  void Function(FullScreenAlarm alarm)? onFullScreenAlarm;

  FullScreenAlarm? _launchedAlarm;

  /// The full-screen alarm that cold-started the app, once (then it resets).
  FullScreenAlarm? takeLaunchedAlarm() {
    final a = _launchedAlarm;
    _launchedAlarm = null;
    return a;
  }

  bool _launchedForPlan = false;

  /// True once if the app was cold-started by tapping a planning notification (then it resets).
  bool takeLaunchedForPlan() {
    final v = _launchedForPlan;
    _launchedForPlan = false;
    return v;
  }

  // iOS keeps only the 64 soonest pending notifications.
  static final _maxScheduled = Platform.isIOS ? 60 : 300;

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
      _launchedForWeekly =
          d?.didNotificationLaunchApp == true &&
          isWeeklyReportTap(payload: r?.payload, actionId: r?.actionId);
      if (d?.didNotificationLaunchApp == true && (r?.actionId ?? '').isEmpty) {
        _launchedAlarm = parseFullScreenAlarm(
          r?.payload,
          notificationId: r?.id,
        );
      }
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
    if (isWeeklyReportTap(payload: r.payload, actionId: r.actionId)) {
      onWeeklyReportTapped?.call();
      return;
    }
    // the system opened us for a full-screen alarm (or the user tapped one): the alarm screen takes over
    if ((r.actionId ?? '').isEmpty) {
      final a = parseFullScreenAlarm(r.payload, notificationId: r.id);
      if (a != null) {
        onFullScreenAlarm?.call(a);
        return;
      }
    }
    final done = await handleDoneResponse(r, plugin: _plugin);
    if (done != null) {
      onDone?.call(done);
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
      // Exact alarms (SCHEDULE_EXACT_ALARM, not pre-granted on Android 13+) are NOT requested here: that would throw
      // the user into a system settings page right after the notification dialog, with no explanation. The
      // onboarding card, Alarm reliability and the Today banner ask for it with a sentence on why.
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
    List<RamadanAlarm> ramadan = const [],
    FullScreenMode fullScreen = FullScreenMode.off,
    List<WeeklyNudge> weekly = const [],
    List<PrayerAlarm> prayerAlarms = const [],
  }) async {
    if (!_ready) return;
    // Overwrite by id first, then drop only the stale ones — a crash half-way never leaves the user with no
    // alarms, and a notification that is ringing right now is left alone.
    final keep = <int>{};
    final now = DateTime.now();
    // a "Test my alarm" that is still waiting must survive this clean-up
    final testAtMs = (await SharedPreferences.getInstance()).getInt(
      kAlarmTestAtKey,
    );
    if (testAtMs != null) {
      final testAt = DateTime.fromMillisecondsSinceEpoch(testAtMs);
      if (testAt.isAfter(now)) {
        keep.add(kTestAlarmId);
        await _scheduleTest(testAt);
      }
    }
    final upcoming = planTaskAlarms(tasks, now);

    for (final n in planning) {
      keep.add(n.id);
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

    for (final w in weekly) {
      keep.add(w.id);
      await _scheduleAt(
        _plugin,
        id: w.id,
        title: w.title,
        body: w.body,
        at: tz.TZDateTime.from(w.at, tz.local),
        details: weeklyReportDetails(),
        payload: kWeeklyReportPayload,
      );
    }

    // Sehri wakes you like an alarm clock; Iftar is a normal (sounding) reminder
    for (final r in ramadan) {
      keep.add(r.id);
      await _scheduleAt(
        _plugin,
        id: r.id,
        title: r.title,
        body: r.body,
        at: tz.TZDateTime.from(r.at, tz.local),
        details: r.event == FastEvent.sehri
            ? alarmDetails(
                snoozeMinutes,
                withActions: false,
                fullScreen: fullScreen != FullScreenMode.off,
              )
            : ramadanDetails(),
        payload: r.event == FastEvent.sehri && fullScreen != FullScreenMode.off
            ? sehriPayload(title: r.title, body: r.body)
            : null,
      );
    }

    // prayer alarms: the same alarm-clock channel as Sehri (no action buttons)
    for (final a in prayerAlarms) {
      keep.add(a.id);
      await _scheduleAt(
        _plugin,
        id: a.id,
        title: a.title,
        body: a.body,
        at: tz.TZDateTime.from(a.at, tz.local),
        details: alarmDetails(snoozeMinutes, withActions: false),
      );
    }

    // iOS keeps only the 64 soonest pending notifications: leave room for the planning, Ramadan and prayer ones
    final room =
        (_maxScheduled +
                4 -
                planning.length -
                ramadan.length -
                weekly.length -
                prayerAlarms.length)
            .clamp(20, _maxScheduled);
    for (final a in upcoming.take(room)) {
      final body = a.body();
      final fs = isFullScreenFor(a.task, fullScreen);
      keep.add(a.id);
      await _scheduleAt(
        _plugin,
        id: a.id,
        title: '⏰ ${a.task.title}',
        body: body,
        at: tz.TZDateTime.from(a.at, tz.local),
        details: alarmDetails(snoozeMinutes, fullScreen: fs),
        payload: snoozePayload(
          taskId: a.task.id,
          title: a.task.title,
          body: body,
          fullScreen: fs,
        ),
      );
    }
    try {
      for (final p in await _plugin.pendingNotificationRequests()) {
        if (!keep.contains(p.id)) await _plugin.cancel(id: p.id);
      }
    } catch (e) {
      debugPrint('cleanup failed: $e');
    }
  }

  /// Removes the alarm channels of earlier tone / vibration choices, so the system's settings list stays tidy.
  Future<void> dropStaleAlarmChannels() async {
    if (!_ready || kIsWeb || !Platform.isAndroid) return;
    try {
      final android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      final current = alarmChannelId();
      for (final c in await android?.getNotificationChannels() ?? const []) {
        if (c.id.startsWith(_channelId) && c.id != current) {
          await android?.deleteNotificationChannel(channelId: c.id);
        }
      }
    } catch (_) {}
  }

  Future<void> cancelAll() async {
    if (_ready) await _plugin.cancelAll();
  }

  /// Stops every ring of one task (early, at the time, follow-up) — shown or still scheduled.
  Future<void> cancelTaskAlarms(String taskId) async {
    if (!_ready) return;
    try {
      for (final id in taskNotificationIds(taskId)) {
        await _plugin.cancel(id: id);
      }
    } catch (_) {}
  }

  /// Stops one ringing / scheduled notification.
  Future<void> cancel(int id) async {
    if (_ready) await _plugin.cancel(id: id);
  }

  /// "Ring again in N minutes" for a Sehri alarm (it belongs to no task, so no server snooze).
  Future<void> snoozeSehri(FullScreenAlarm a, int minutes) async {
    if (!_ready) return;
    final id = a.notificationId ?? kRamadanIdBase;
    await _plugin.cancel(id: id);
    await _scheduleAt(
      _plugin,
      id: id,
      title: a.title,
      body: a.body,
      at: tz.TZDateTime.now(tz.UTC).add(Duration(minutes: minutes)),
      details: alarmDetails(
        defaultSnoozeMinutes,
        withActions: false,
        fullScreen: true,
      ),
      payload: sehriPayload(title: a.title, body: a.body),
    );
  }

  /// Android 14+ asks the user to allow full-screen alarms (opens the system page when not allowed yet).
  Future<void> requestFullScreenPermission() async {
    if (!_ready || kIsWeb || !Platform.isAndroid) return;
    try {
      await _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.requestFullScreenIntentPermission();
    } catch (_) {}
  }
}

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'analytics.dart';
import 'notification_service.dart';

/// The notification side of "Test my alarm". The real one talks to [NotificationService]; tests use a fake.
abstract class AlarmTestBackend {
  /// Rings an alarm after [after]; returns when it will ring (null when alarms aren't available here).
  Future<DateTime?> schedule(Duration after);
  Future<void> cancel();

  /// The test notification is on screen, or the user tapped it.
  Future<bool> delivered();
}

class NotificationAlarmTestBackend implements AlarmTestBackend {
  const NotificationAlarmTestBackend();

  @override
  Future<DateTime?> schedule(Duration after) =>
      NotificationService.instance.scheduleTestAlarm(after: after);

  @override
  Future<void> cancel() => NotificationService.instance.cancelTestAlarm();

  @override
  Future<bool> delivered() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload(); // a tap handled while the screen was away
    if (prefs.getBool(kAlarmTestTappedKey) ?? false) return true;
    return NotificationService.instance.testAlarmShown();
  }
}

/// One finished test.
class AlarmTestResult {
  const AlarmTestResult(this.at, this.ok);
  final DateTime at;
  final bool ok;

  Map<String, dynamic> toJson() => {'at': at.millisecondsSinceEpoch, 'ok': ok};
  static AlarmTestResult? tryParse(Object? j) {
    if (j is! Map) return null;
    final at = j['at'], ok = j['ok'];
    if (at is! int || ok is! bool) return null;
    return AlarmTestResult(DateTime.fromMillisecondsSinceEpoch(at), ok);
  }
}

enum AlarmTestPhase {
  /// Nothing running.
  idle,

  /// Scheduled; the alarm hasn't rung yet.
  waiting,

  /// The time passed but we could not see the notification (it may have been dismissed): ask the user.
  needsAnswer,
}

/// "Test my alarm": rings a real alarm about a minute from now and remembers whether it worked.
/// The state is kept in SharedPreferences, so it survives closing the app while waiting for the alarm.
class AlarmTestController extends ChangeNotifier {
  AlarmTestController({
    required this.prefs,
    AlarmTestBackend? backend,
    DateTime Function()? clock,
  }) : backend = backend ?? const NotificationAlarmTestBackend(),
       _now = clock ?? DateTime.now;

  final SharedPreferences prefs;
  final AlarmTestBackend backend;
  final DateTime Function() _now;

  static const wait = Duration(minutes: 1);

  /// After the alarm time we give the phone this long to show the notification before asking the user.
  static const grace = Duration(seconds: 20);
  static const keepResults = 5;
  static const kHistoryKey = 'alarmTestHistory';

  AlarmTestPhase phase = AlarmTestPhase.idle;
  DateTime? at;
  bool busy = false;
  bool unavailable = false;
  List<AlarmTestResult> history = [];

  AlarmTestResult? get last => history.isEmpty ? null : history.first;

  /// Reads the saved history / pending test and, if the alarm time has passed, works out how it went.
  Future<void> load() async {
    history = _readHistory();
    final ms = prefs.getInt(kAlarmTestAtKey);
    at = ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
    phase = at == null ? AlarmTestPhase.idle : AlarmTestPhase.waiting;
    notifyListeners();
    await check();
  }

  List<AlarmTestResult> _readHistory() {
    try {
      final raw = prefs.getString(kHistoryKey);
      if (raw == null) return [];
      return [
        for (final j in jsonDecode(raw) as List) ?AlarmTestResult.tryParse(j),
      ];
    } catch (_) {
      return [];
    }
  }

  Future<void> _record(bool ok) async {
    track(
      ok ? AnalyticsEvent.reminderTestOk : AnalyticsEvent.reminderTestFailed,
    );
    history = [
      AlarmTestResult(_now(), ok),
      ...history,
    ].take(keepResults).toList();
    await prefs.setString(
      kHistoryKey,
      jsonEncode([for (final r in history) r.toJson()]),
    );
    await prefs.remove(kAlarmTestAtKey);
    await prefs.remove(kAlarmTestTappedKey);
    at = null;
    phase = AlarmTestPhase.idle;
  }

  /// Schedules the alarm. Returns false when this phone can't ring alarms from the app.
  Future<bool> start() async {
    if (busy || phase != AlarmTestPhase.idle) return false;
    busy = true;
    unavailable = false;
    notifyListeners();
    try {
      final when = await backend.schedule(wait);
      if (when == null) {
        unavailable = true;
        return false;
      }
      at = when;
      await prefs.setInt(kAlarmTestAtKey, when.millisecondsSinceEpoch);
      await prefs.remove(kAlarmTestTappedKey);
      phase = AlarmTestPhase.waiting;
      return true;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  /// The user pressed Cancel: nothing is recorded.
  Future<void> cancel() async {
    await backend.cancel();
    await prefs.remove(kAlarmTestAtKey);
    await prefs.remove(kAlarmTestTappedKey);
    at = null;
    phase = AlarmTestPhase.idle;
    notifyListeners();
  }

  /// Seconds until the alarm (0 once it is due).
  int get secondsLeft {
    final t = at;
    if (t == null) return 0;
    final d = t.difference(_now()).inSeconds;
    return d < 0 ? 0 : d;
  }

  /// Call every few seconds and when the app comes back: records "worked" as soon as the notification was seen, and
  /// asks the user if it was not.
  Future<void> check() async {
    final t = at;
    if (t == null || phase == AlarmTestPhase.idle) return;
    if (_now().isBefore(t)) return;
    if (await backend.delivered()) {
      await _record(true);
      notifyListeners();
      return;
    }
    if (_now().isAfter(t.add(grace)) && phase != AlarmTestPhase.needsAnswer) {
      phase = AlarmTestPhase.needsAnswer;
      notifyListeners();
    }
  }

  /// The user's own answer to "Did the alarm ring?".
  Future<void> answer(bool rang) async {
    await backend.cancel(); // silences it if it is still sounding
    await _record(rang);
    notifyListeners();
  }
}

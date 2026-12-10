import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/models.dart';
import '../l10n/lang.dart';

/// Pure snooze helpers (no Flutter plugins), so they are unit-testable and safe to use from the
/// background isolate that handles notification actions while the app is closed.

const kLocalSnoozesKey = 'localSnoozes';
const kSnoozeMinutesKey = 'snoozeMinutes';
const snoozeActionPrefix = 'snooze:';
const snoozeLengthOptions = <int>[5, 10, 15, 30];
const defaultSnoozeMinutes = 10;

String snoozeActionId(int minutes) => '$snoozeActionPrefix$minutes';

String snoozeLabel(int minutes) => isBn
    ? (minutes % 60 == 0
          ? '${bnDigits('${minutes ~/ 60}')} ঘণ্টা'
          : '${bnDigits('$minutes')} মিনিট')
    : (minutes == 60
          ? '1 hour'
          : (minutes % 60 == 0 ? '${minutes ~/ 60} hours' : '$minutes min'));

/// Snoozes made on this device (taskId -> epoch ms), e.g. from a notification action while the app
/// was closed. The sync merges them with the server value so a re-sync never cancels a snooze.
class SnoozeMap {
  SnoozeMap([Map<String, int>? initial]) : _m = {...?initial};

  final Map<String, int> _m;

  factory SnoozeMap.decode(String? raw) {
    if (raw == null || raw.isEmpty) return SnoozeMap();
    try {
      final j = jsonDecode(raw);
      if (j is! Map) return SnoozeMap();
      return SnoozeMap({
        for (final e in j.entries)
          if (e.value is num) e.key.toString(): (e.value as num).toInt(),
      });
    } catch (_) {
      return SnoozeMap();
    }
  }

  String encode() => jsonEncode(_m);
  int get length => _m.length;
  Map<String, int> toMap() => Map.of(_m);

  void set(String taskId, DateTime until) =>
      _m[taskId] = until.millisecondsSinceEpoch;
  bool remove(String taskId) => _m.remove(taskId) != null;

  /// The snooze time if it is still in the future, else null.
  DateTime? untilFor(String taskId, DateTime now) {
    final ms = _m[taskId];
    if (ms == null) return null;
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    return d.isAfter(now) ? d : null;
  }

  /// Drops entries that already rang. Returns how many were removed.
  int prune(DateTime now) {
    final before = _m.length;
    _m.removeWhere(
      (_, ms) => !DateTime.fromMillisecondsSinceEpoch(ms).isAfter(now),
    );
    return before - _m.length;
  }
}

/// max(local snooze, server snooze) wins; completed tasks are never snoozed.
Task applyLocalSnooze(Task t, SnoozeMap local, DateTime now) {
  if (t.completed) return t;
  final l = local.untilFor(t.id, now);
  if (l == null) return t;
  final s = t.snoozedUntil;
  if (s != null && !s.isBefore(l)) return t;
  return t.copyWith(snoozedUntil: l);
}

Future<SnoozeMap> loadSnoozes(SharedPreferences p) async {
  await p.reload(); // the background isolate may have written since our cache was filled
  return SnoozeMap.decode(p.getString(kLocalSnoozesKey));
}

Future<void> saveSnoozes(SharedPreferences p, SnoozeMap m) =>
    p.setString(kLocalSnoozesKey, m.encode());

/// Payload carried by every alarm notification so an action can act on it with the app closed.
String snoozePayload({
  required String taskId,
  required String title,
  required String body,
  bool fullScreen = false,
}) => jsonEncode({
  'id': taskId,
  'title': title,
  'body': body,
  // the Android side looks for exactly `"fs":1` to show the app over the lock screen
  if (fullScreen) 'fs': 1,
});

/// Payload of a full-screen Sehri alarm (it belongs to no task).
String sehriPayload({required String title, required String body}) =>
    jsonEncode({'kind': 'sehri', 'title': title, 'body': body, 'fs': 1});

/// A full-screen alarm the app should put on screen: opened by the system (screen locked) or tapped.
class FullScreenAlarm {
  const FullScreenAlarm({
    required this.title,
    required this.body,
    this.taskId,
    this.notificationId,
  });

  /// null for a Sehri alarm.
  final String? taskId;
  final String title, body;

  /// The ringing notification (to stop it).
  final int? notificationId;

  bool get isSehri => taskId == null;
}

/// Reads a full-screen alarm out of a notification payload; null for anything else.
FullScreenAlarm? parseFullScreenAlarm(String? payload, {int? notificationId}) {
  if (payload == null) return null;
  try {
    final j = jsonDecode(payload);
    if (j is! Map || j['fs'] != 1) return null;
    final id = j['id'];
    if (id is! String && j['kind'] != 'sehri') return null;
    return FullScreenAlarm(
      taskId: id is String ? id : null,
      title: (j['title'] as String?) ?? '',
      body: (j['body'] as String?) ?? '',
      notificationId: notificationId,
    );
  } catch (_) {
    return null;
  }
}

class SnoozeRequest {
  const SnoozeRequest({
    required this.taskId,
    required this.title,
    required this.body,
    required this.minutes,
    this.fullScreen = false,
  });
  final String taskId, title, body;
  final int minutes;

  /// The alarm was full-screen; its snoozed repeat is too.
  final bool fullScreen;
}

/// Understands a notification response: only a `snooze:<minutes>` action with a valid payload counts.
SnoozeRequest? parseSnoozeResponse({String? actionId, String? payload}) {
  if (actionId == null ||
      !actionId.startsWith(snoozeActionPrefix) ||
      payload == null) {
    return null;
  }
  final minutes = int.tryParse(actionId.substring(snoozeActionPrefix.length));
  if (minutes == null || minutes < 1 || minutes > 1440) return null;
  try {
    final j = jsonDecode(payload);
    if (j is! Map || j['id'] is! String) return null;
    return SnoozeRequest(
      taskId: j['id'] as String,
      title: (j['title'] as String?) ?? 'Task',
      body: (j['body'] as String?) ?? '',
      minutes: minutes,
      fullScreen: j['fs'] == 1,
    );
  } catch (_) {
    return null;
  }
}

// ------------------------------------------------------------------ "Done" from the notification
/// The "Done" button on an alarm. With the app closed it only records the task id here; the app ticks it off
/// (and syncs it) the next time it runs.
const doneActionId = 'done';
const kPendingDoneKey = 'pendingDone';

/// The task id of a "Done" action with a valid alarm payload, else null.
String? parseDoneResponse({String? actionId, String? payload}) {
  if (actionId != doneActionId || payload == null) return null;
  try {
    final j = jsonDecode(payload);
    return (j is Map && j['id'] is String) ? j['id'] as String : null;
  } catch (_) {
    return null;
  }
}

Future<void> addPendingDone(SharedPreferences p, String taskId) async {
  await p.reload();
  final list = p.getStringList(kPendingDoneKey) ?? <String>[];
  if (!list.contains(taskId)) {
    await p.setStringList(kPendingDoneKey, [...list, taskId]);
  }
}

/// The ids recorded by [addPendingDone], removed from storage.
Future<List<String>> takePendingDone(SharedPreferences p) async {
  await p.reload();
  final list = p.getStringList(kPendingDoneKey) ?? const <String>[];
  if (list.isNotEmpty) await p.remove(kPendingDoneKey);
  return list;
}

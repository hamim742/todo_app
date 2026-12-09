import '../models/models.dart';
import '../models/planning.dart';
import '../utils/dates.dart';

/// Payload on every planning notification: tapping it opens the "plan tomorrow" flow.
const kPlanPayload = 'plan:tomorrow';

/// True for a plain tap on a planning notification (not an action button).
bool isPlanTap({String? payload, String? actionId}) =>
    payload == kPlanPayload && (actionId == null || actionId.isEmpty);

/// Notification ids reserved for planning (task alarms are kept below [kPlanningIdBase], see `notificationIdFor`).
const kPlanningIdBase = 2000000000;
const _idSlots = 50000; // days, wrapped — far more than the 7-day horizon needs

enum PlanKind { start, lastCall }

/// One notification the scheduler wants on the device.
class PlannedNotification {
  const PlannedNotification({
    required this.id,
    required this.at,
    required this.title,
    required this.body,
    required this.kind,
    required this.forDay,
  });

  final int id;
  final DateTime at;
  final String title, body;
  final PlanKind kind;

  /// The day being planned (the day AFTER the one the notification fires on).
  final DateTime forDay;

  @override
  String toString() => 'PlannedNotification(${kind.name} at $at for $forDay)';
}

/// Stable, collision-free id: one per (day, kind) inside the reserved range.
int planningNotificationId(DateTime day, PlanKind kind) {
  final n = DateTime.utc(
    day.year,
    day.month,
    day.day,
  ).difference(DateTime.utc(2020)).inDays;
  return kPlanningIdBase + (n % _idSlots) * 2 + kind.index;
}

/// The wording (English, or Bangla when the phone's language is Bangla).
({String title, String body}) planningText(
  PlanKind kind, {
  required bool bangla,
}) => switch ((kind, bangla)) {
  (PlanKind.start, false) => (
    title: 'Plan tomorrow',
    body: "Add tomorrow's tasks — tap to speak or type them.",
  ),
  (PlanKind.lastCall, false) => (
    title: 'Last call to plan tomorrow',
    body:
        "Add tomorrow's tasks before the day ends — tap to speak or type them.",
  ),
  (PlanKind.start, true) => (
    title: 'আগামীকালের প্ল্যান করুন',
    body: 'আগামীকালের কাজগুলো যোগ করুন — বলুন বা লিখুন।',
  ),
  (PlanKind.lastCall, true) => (
    title: 'আগামীকালের প্ল্যান করার শেষ সুযোগ',
    body: 'দিন শেষ হওয়ার আগে আগামীকালের কাজগুলো যোগ করুন — বলুন বা লিখুন।',
  ),
};

/// Which "plan tomorrow" notifications should exist right now (pure — unit-tested).
///
/// For each of the next [horizonDays] days D (today first):
///  • skipped entirely when tasks already exist on D+1 — the user has planned, no nagging;
///  • a **start** notification at D + start time, when that is still in the future;
///  • a **last call** at the end of the window (clamped to 23:59 so it is still about "tomorrow"),
///    when that is in the future and later than the start.
List<PlannedNotification> planPlanningNotifications({
  required DateTime now,
  required PlanningSettings settings,
  required Iterable<Task> tasks,
  bool bangla = false,
  int horizonDays = 7,
}) {
  if (!settings.enabled) return const [];
  final planned = <DateTime>{for (final t in tasks) dateOnly(t.dueAt)};
  final out = <PlannedNotification>[];
  final today = dateOnly(now);

  for (var i = 0; i < horizonDays; i++) {
    final day = DateTime(today.year, today.month, today.day + i);
    final target = DateTime(day.year, day.month, day.day + 1);
    if (planned.contains(target)) continue;

    final start = settings.startOn(day);
    if (start.isAfter(now)) {
      final t = planningText(PlanKind.start, bangla: bangla);
      out.add(
        PlannedNotification(
          id: planningNotificationId(day, PlanKind.start),
          at: start,
          title: t.title,
          body: t.body,
          kind: PlanKind.start,
          forDay: target,
        ),
      );
    }

    var last = settings.endOn(day);
    final endOfDay = DateTime(day.year, day.month, day.day, 23, 59);
    if (last.isAfter(endOfDay)) last = endOfDay;
    if (last.isAfter(start) && last.isAfter(now)) {
      final t = planningText(PlanKind.lastCall, bangla: bangla);
      out.add(
        PlannedNotification(
          id: planningNotificationId(day, PlanKind.lastCall),
          at: last,
          title: t.title,
          body: t.body,
          kind: PlanKind.lastCall,
          forDay: target,
        ),
      );
    }
  }
  out.sort((a, b) => a.at.compareTo(b.at));
  return out;
}

/// Should the Today tab show its "Plan tomorrow" card? Planning is on, tomorrow is empty, and today's planning time
/// has arrived (during the window and for the rest of the evening).
bool showPlanCard({
  required DateTime now,
  required PlanningSettings settings,
  required int tomorrowCount,
}) =>
    settings.enabled &&
    tomorrowCount == 0 &&
    now.hour * 60 + now.minute >= settings.startMinutes;

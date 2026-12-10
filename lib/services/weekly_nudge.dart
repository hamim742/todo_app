// "Your weekly report is ready" — a gentle notification every Friday evening (Bangladesh's weekend) that opens the
// shareable weekly report card. Scheduled ahead like the other reminders, so the text is general (no counts that
// could be out of date by Friday). Pure planning — unit-tested in test/weekly_nudge_test.dart.

import '../l10n/lang.dart';

/// Payload on the notification: tapping it opens the weekly report.
const kWeeklyReportPayload = 'report:weekly';

/// Notification ids: above the Ramadan range, below the test alarm.
const kWeeklyReportIdBase = 2100200000;

/// Friday, 8:00 PM.
const kWeeklyReportWeekday = DateTime.friday;
const kWeeklyReportHour = 20;

class WeeklyNudge {
  const WeeklyNudge({
    required this.id,
    required this.at,
    required this.title,
    required this.body,
  });
  final int id;
  final DateTime at;
  final String title, body;

  @override
  String toString() => 'WeeklyNudge($at)';
}

int weeklyNudgeId(DateTime day) {
  final n = DateTime.utc(
    day.year,
    day.month,
    day.day,
  ).difference(DateTime.utc(2020)).inDays;
  return kWeeklyReportIdBase + n % 50000;
}

/// The next [count] Friday-evening nudges after [now]. None when switched off, or before the user has any task
/// (there is nothing to report yet).
List<WeeklyNudge> planWeeklyNudges({
  required DateTime now,
  required bool enabled,
  required bool hasTasks,
  int count = 2,
}) {
  if (!enabled || !hasTasks) return const [];
  var day = DateTime(now.year, now.month, now.day);
  while (day.weekday != kWeeklyReportWeekday) {
    day = DateTime(day.year, day.month, day.day + 1);
  }
  final out = <WeeklyNudge>[];
  while (out.length < count) {
    final at = DateTime(day.year, day.month, day.day, kWeeklyReportHour);
    if (at.isAfter(now)) {
      out.add(
        WeeklyNudge(
          id: weeklyNudgeId(day),
          at: at,
          title: tr(
            '🎉 Your weekly report is ready',
            '🎉 আপনার সপ্তাহের রিপোর্ট তৈরি',
          ),
          body: tr(
            'See how your week went — and share it if you like.',
            'দেখুন এই সপ্তাহে কতটা এগোলেন — চাইলে বন্ধুদের সাথে শেয়ার করুন।',
          ),
        ),
      );
    }
    day = DateTime(day.year, day.month, day.day + 7);
  }
  return out;
}

/// True for a plain tap on the weekly-report notification.
bool isWeeklyReportTap({String? payload, String? actionId}) =>
    payload == kWeeklyReportPayload && (actionId == null || actionId.isEmpty);

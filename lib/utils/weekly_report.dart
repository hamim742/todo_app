// The weekly report card: the last 7 days (today included) in numbers — a picture people can share on Facebook /
// Messenger. Pure (unit-tested in test/weekly_report_test.dart). It never contains task titles.

import '../l10n/lang.dart';
import '../models/models.dart';
import 'bangla_format.dart';
import 'completed_stats.dart';
import 'dates.dart';

class WeeklyReport {
  const WeeklyReport({
    required this.from,
    required this.to,
    required this.done,
    required this.onTimeRate,
    required this.streak,
    required this.perDay,
    required this.bestDay,
    required this.previousWeekDone,
    required this.missed,
  });

  /// First and last day of the week (dates only; [to] is today).
  final DateTime from, to;

  /// Tasks ticked off in these 7 days.
  final int done;

  /// Of those, the share finished by their deadline (0..100); null when nothing was done.
  final int? onTimeRate;

  /// Days in a row with something done, ending today (or yesterday).
  final int streak;

  /// Completions per day, oldest first (7 entries).
  final List<DayCount> perDay;

  /// The day with the most done (null when nothing was done).
  final DateTime? bestDay;

  /// The 7 days before, for "better than last week".
  final int previousWeekDone;

  /// Tasks due this week whose time passed without being done.
  final int missed;

  int get changeFromLastWeek => done - previousWeekDone;
}

WeeklyReport weeklyReport(List<Task> tasks, DateTime now) {
  final today = dateOnly(now);
  final from = DateTime(today.year, today.month, today.day - 6);
  final prevFrom = DateTime(today.year, today.month, today.day - 13);
  bool inRange(DateTime d, DateTime a, DateTime b) {
    final x = dateOnly(d);
    return !x.isBefore(a) && !x.isAfter(b);
  }

  final done = tasks
      .where((t) => t.completed && inRange(completionTime(t), from, today))
      .toList();
  final previous = tasks
      .where(
        (t) =>
            t.completed &&
            inRange(
              completionTime(t),
              prevFrom,
              DateTime(from.year, from.month, from.day - 1),
            ),
      )
      .length;
  final stats = computeStats(tasks, now); // streak + the 7-day chart
  DayCount? best;
  for (final d in stats.last7) {
    if (d.count > 0 && (best == null || d.count >= best.count)) best = d;
  }
  final missed = tasks
      .where(
        (t) =>
            !t.completed &&
            t.dueAt.isBefore(now) &&
            inRange(t.dueAt, from, today),
      )
      .length;
  return WeeklyReport(
    from: from,
    to: today,
    done: done.length,
    onTimeRate: done.isEmpty
        ? null
        : (done.where(isOnTime).length * 100 / done.length).round(),
    streak: stats.streak,
    perDay: stats.last7,
    bestDay: best?.date,
    previousWeekDone: previous,
    missed: missed,
  );
}

/// "৪–১০ ডিসেম্বর" / "Dec 4–10"; across months "২৮ নভেম্বর – ৪ ডিসেম্বর".
String weekRangeLabel(WeeklyReport r) {
  final a = r.from, b = r.to;
  if (isBn) {
    return a.month == b.month
        ? '${bnDigits('${a.day}')}–${bnDigits('${b.day}')} ${banglaMonths[b.month - 1]}'
        : '${bnDigits('${a.day}')} ${banglaMonths[a.month - 1]} – ${bnDigits('${b.day}')} ${banglaMonths[b.month - 1]}';
  }
  const m = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return a.month == b.month
      ? '${m[b.month - 1]} ${a.day}–${b.day}'
      : '${m[a.month - 1]} ${a.day} – ${m[b.month - 1]} ${b.day}';
}

/// "বুধবার" / "Wednesday".
String weekdayName(DateTime d) {
  const en = [
    'Sunday',
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
  ];
  return isBn ? banglaWeekdays[d.weekday % 7] : en[d.weekday % 7];
}

/// One encouraging line for the card, picked from how the week went.
String reportHeadline(WeeklyReport r) {
  if (r.done == 0) {
    return tr('A fresh week — a fresh start 🌱', 'নতুন সপ্তাহ, নতুন শুরু 🌱');
  }
  if (r.streak >= 7) {
    return tr('7 days in a row — amazing! 🔥', 'টানা ৭ দিন — অসাধারণ! 🔥');
  }
  if ((r.onTimeRate ?? 0) >= 80 && r.done >= 10) {
    return tr('A great week, all on time ✨', 'দারুণ সপ্তাহ, সব সময়মতো ✨');
  }
  if (r.changeFromLastWeek > 0 && r.previousWeekDone > 0) {
    return tr('Better than last week! 💪', 'গত সপ্তাহের চেয়ে ভালো! 💪');
  }
  return tr('Keep going! 👏', 'এভাবেই এগিয়ে চলুন! 👏');
}

/// The text that goes with the shared picture.
String reportShareText(WeeklyReport r, String storeUrl) {
  final base = tr(
    'This week I finished ${r.done} task${r.done == 1 ? '' : 's'} with Gochano Life!',
    'এই সপ্তাহে গোছানো লাইফ দিয়ে ${bnDigits('${r.done}')}টা কাজ শেষ করলাম!',
  );
  return storeUrl.isEmpty ? base : '$base $storeUrl';
}

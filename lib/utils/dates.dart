import 'package:intl/intl.dart';

/// Which block of the Today/Upcoming screens a task belongs to.
enum DaySection { overdue, today, tomorrow, later }

DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

/// Whole calendar days from [now]'s date to [d]'s date (DST-safe).
int dayDiff(DateTime d, DateTime now) =>
    DateTime.utc(d.year, d.month, d.day).difference(DateTime.utc(now.year, now.month, now.day)).inDays;

/// A task may only be ticked off on its own day (or later) — never days in advance.
bool isFutureDay(DateTime due, DateTime now) => dayDiff(due, now) > 0;

DaySection sectionFor(DateTime due, {required bool missed, required DateTime now}) {
  if (missed) return DaySection.overdue;
  final diff = dayDiff(due, now);
  if (diff <= 0) return DaySection.today;
  if (diff == 1) return DaySection.tomorrow;
  return DaySection.later;
}

String relativeDay(DateTime d, DateTime now) => switch (dayDiff(d, now)) {
      0 => 'Today',
      1 => 'Tomorrow',
      -1 => 'Yesterday',
      _ => DateFormat('EEE, MMM d').format(d),
    };

String timeLabel(DateTime d) => DateFormat('h:mm a').format(d);

/// "Today · 5:00 PM", "Tomorrow · 9:00 AM", "Mon, Dec 2 · 9:00 AM"
String dueLabel(DateTime d, DateTime now) => '${relativeDay(d, now)} · ${timeLabel(d)}';

String completeOnLabel(DateTime due) => 'You can complete this on ${DateFormat('EEE, MMM d').format(due)}';

String greeting(DateTime now) {
  if (now.hour < 5) return 'Good night';
  if (now.hour < 12) return 'Good morning';
  if (now.hour < 17) return 'Good afternoon';
  if (now.hour < 21) return 'Good evening';
  return 'Good night';
}

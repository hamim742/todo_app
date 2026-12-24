import 'package:intl/intl.dart';

import '../l10n/lang.dart';
import 'bangla_format.dart';

/// Which block of the Today/Upcoming screens a task belongs to.
enum DaySection { overdue, today, tomorrow, later }

DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

/// Whole calendar days from [now]'s date to [d]'s date (DST-safe).
int dayDiff(DateTime d, DateTime now) => DateTime.utc(
  d.year,
  d.month,
  d.day,
).difference(DateTime.utc(now.year, now.month, now.day)).inDays;

/// A task may only be ticked off on its own day (or later) — never days in advance.
bool isFutureDay(DateTime due, DateTime now) => dayDiff(due, now) > 0;

DaySection sectionFor(
  DateTime due, {
  required bool missed,
  required DateTime now,
}) {
  if (missed) return DaySection.overdue;
  final diff = dayDiff(due, now);
  if (diff <= 0) return DaySection.today;
  if (diff == 1) return DaySection.tomorrow;
  return DaySection.later;
}

String relativeDay(DateTime d, DateTime now) => isBn
    ? banglaDayLabel(d, now)
    : switch (dayDiff(d, now)) {
        0 => 'Today',
        1 => 'Tomorrow',
        -1 => 'Yesterday',
        _ => DateFormat('EEE, MMM d').format(d),
      };

/// "5:00 PM" / "বিকাল ৫:০০"
String timeLabel(DateTime d) =>
    isBn ? banglaTime(d) : DateFormat('h:mm a').format(d);

/// "Fri, Dec 4" / "শুক্রবার, ৪ ডিসেম্বর"
String shortDate(DateTime d) =>
    isBn ? banglaDate(d) : DateFormat('EEE, MMM d').format(d);

/// "Friday, December 4" / "শুক্রবার, ৪ ডিসেম্বর"
String longDate(DateTime d) =>
    isBn ? banglaDate(d) : DateFormat('EEEE, MMMM d').format(d);

/// "Dec 4, 2026" / "৪ ডিসেম্বর ২০২৬"
String fullDate(DateTime d) =>
    isBn ? banglaDateWithYear(d) : DateFormat.yMMMd().format(d);

/// "Friday, Dec 4 · 5:00 PM" / "শুক্রবার, ৪ ডিসেম্বর · বিকাল ৫:০০"
String dateTimeLabel(DateTime d) => isBn
    ? '${banglaDate(d)} · ${banglaTime(d)}'
    : DateFormat('EEEE, MMM d · h:mm a').format(d);

/// "Today · 5:00 PM", "Tomorrow · 9:00 AM", "Mon, Dec 2 · 9:00 AM"
String dueLabel(DateTime d, DateTime now) =>
    '${relativeDay(d, now)} · ${timeLabel(d)}';

String completeOnLabel(DateTime due) => tr(
  'You can complete this on ${shortDate(due)}',
  '${shortDate(due)} তারিখে এটা শেষ করা যাবে',
);

String greeting(DateTime now) {
  if (now.hour < 5) return tr('Good night', 'শুভ রাত্রি');
  if (now.hour < 12) return tr('Good morning', 'শুভ সকাল');
  if (now.hour < 17) return tr('Good afternoon', 'শুভ দুপুর');
  if (now.hour < 21) return tr('Good evening', 'শুভ সন্ধ্যা');
  return tr('Good night', 'শুভ রাত্রি');
}

/// "আজ পরে" for a missed task: an hour from now, rounded up to :00 / :30.
DateTime laterTodaySlot(DateTime now) {
  final x = now.add(const Duration(hours: 1));
  final hour = DateTime(x.year, x.month, x.day, x.hour);
  return x.minute == 0
      ? hour
      : hour.add(Duration(minutes: x.minute <= 30 ? 30 : 60));
}

/// Late in the evening that slot is past midnight, so only "কাল" is offered.
bool canRescheduleLaterToday(DateTime now) {
  final s = laterTodaySlot(now);
  return s.year == now.year && s.month == now.month && s.day == now.day;
}

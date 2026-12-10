import '../models/models.dart';
import 'dates.dart';
import '../l10n/lang.dart';

/// Filter chips on the Completed page.
enum CompletedFilter { all, week, onTime, late }

extension CompletedFilterLabel on CompletedFilter {
  String get label => switch (this) {
    CompletedFilter.all => tr('All', 'সব'),
    CompletedFilter.week => tr('This week', 'এই সপ্তাহ'),
    CompletedFilter.onTime => tr('On time', 'সময়মতো'),
    CompletedFilter.late => tr('Late', 'দেরিতে'),
  };
}

/// When the task was finished. Older tasks may lack `completedAt`; the deadline is the fallback,
/// which also counts them as "on time" (we cannot know better).
DateTime completionTime(Task t) => t.completedAt ?? t.dueAt;

bool isOnTime(Task t) => !completionTime(t).isAfter(t.dueAt);

/// How late the task was finished, or null if it was on time.
Duration? lateBy(Task t) =>
    isOnTime(t) ? null : completionTime(t).difference(t.dueAt);

/// "Late by 25 min", "Late by 2 h", "Late by 1 d".
String lateLabel(Duration d) {
  if (d.inMinutes < 60) {
    return tr(
      'Late by ${d.inMinutes < 1 ? 1 : d.inMinutes} min',
      '${bnDigits('${d.inMinutes < 1 ? 1 : d.inMinutes}')} মিনিট দেরিতে',
    );
  }
  if (d.inHours < 24) {
    return tr(
      'Late by ${d.inHours} h',
      '${bnDigits('${d.inHours}')} ঘণ্টা দেরিতে',
    );
  }
  return tr('Late by ${d.inDays} d', '${bnDigits('${d.inDays}')} দিন দেরিতে');
}

bool _inLast7Days(Task t, DateTime now) {
  final diff = dayDiff(completionTime(t), now);
  return diff <= 0 && diff >= -6;
}

class DayCount {
  const DayCount(this.date, this.label, this.count);
  final DateTime date; // date only
  final String label; // M T W T F S S
  final int count;
}

class CompletedStats {
  const CompletedStats({
    required this.doneToday,
    required this.doneThisWeek,
    required this.doneTotal,
    required this.streak,
    required this.last7,
    required this.onTimeRate,
  });
  final int doneToday, doneThisWeek, doneTotal, streak;
  final List<DayCount> last7; // oldest → today
  final int? onTimeRate; // 0..100, null when nothing is completed
}

// short day names, not single letters: "শ" / "র" said nothing to people
const _weekdayInitials = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _weekdayInitialsBn = [
  'সোম',
  'মঙ্গল',
  'বুধ',
  'বৃহঃ',
  'শুক্র',
  'শনি',
  'রবি',
];

int _dayKey(DateTime d) => d.year * 10000 + d.month * 100 + d.day;

CompletedStats computeStats(List<Task> tasks, DateTime now) {
  final done = tasks.where((t) => t.completed).toList();

  final perDay = <int, int>{};
  for (final t in done) {
    perDay.update(_dayKey(completionTime(t)), (v) => v + 1, ifAbsent: () => 1);
  }

  final today = dateOnly(now);
  final last7 = <DayCount>[
    for (var i = 6; i >= 0; i--)
      () {
        final d = DateTime(
          today.year,
          today.month,
          today.day - i,
        ); // calendar arithmetic: month boundaries + DST safe
        return DayCount(
          d,
          (isBn ? _weekdayInitialsBn : _weekdayInitials)[d.weekday - 1],
          perDay[_dayKey(d)] ?? 0,
        );
      }(),
  ];

  // Streak: consecutive days with a completion, ending today — or yesterday while today is still empty,
  // so it isn't shown as broken before the day is over.
  var cursor = (perDay[_dayKey(today)] ?? 0) > 0
      ? today
      : DateTime(today.year, today.month, today.day - 1);
  var streak = 0;
  while ((perDay[_dayKey(cursor)] ?? 0) > 0) {
    streak++;
    cursor = DateTime(cursor.year, cursor.month, cursor.day - 1);
  }

  final onTime = done.where(isOnTime).length;
  return CompletedStats(
    doneToday: perDay[_dayKey(today)] ?? 0,
    doneThisWeek: done.where((t) => _inLast7Days(t, now)).length,
    doneTotal: done.length,
    streak: streak,
    last7: last7,
    onTimeRate: done.isEmpty ? null : (onTime * 100 / done.length).round(),
  );
}

bool matchesFilter(Task t, CompletedFilter f, DateTime now) => switch (f) {
  CompletedFilter.all => true,
  CompletedFilter.week => _inLast7Days(t, now),
  CompletedFilter.onTime => isOnTime(t),
  CompletedFilter.late => !isOnTime(t),
};

List<Task> applyFilter(List<Task> tasks, CompletedFilter f, DateTime now) =>
    tasks.where((t) => t.completed && matchesFilter(t, f, now)).toList();

Map<CompletedFilter, int> filterCounts(List<Task> tasks, DateTime now) => {
  for (final f in CompletedFilter.values) f: applyFilter(tasks, f, now).length,
};

class DayGroup {
  const DayGroup(this.date, this.label, this.tasks);
  final DateTime date;
  final String label; // Today / Yesterday / Sat, Nov 28
  final List<Task> tasks;
  int get count => tasks.length;
}

/// Completed tasks grouped by the day they were finished, newest day first (and newest first inside a day).
List<DayGroup> groupByCompletionDay(List<Task> tasks, DateTime now) {
  final sorted = tasks.where((t) => t.completed).toList()
    ..sort((a, b) => completionTime(b).compareTo(completionTime(a)));
  final groups = <DayGroup>[];
  for (final t in sorted) {
    final d = dateOnly(completionTime(t));
    if (groups.isNotEmpty && groups.last.date == d) {
      groups.last.tasks.add(t);
    } else {
      groups.add(DayGroup(d, relativeDay(d, now), [t]));
    }
  }
  return groups;
}

String doneTimeLabel(Task t) => tr(
  'Done ${timeLabel(completionTime(t))}',
  '${timeLabel(completionTime(t))}-এ শেষ',
);

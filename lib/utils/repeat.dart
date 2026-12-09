/// Repeat kinds the app and the server understand. 'weekdays' repeats on the days in `repeatDays`.
const kRepeatKinds = [
  'none',
  'daily',
  'weekly',
  'monthly',
  'yearly',
  'weekdays',
];

/// 0 = Sunday … 6 = Saturday (JavaScript `getUTCDay` order, the server's convention).
int _wd0(DateTime d) => d.weekday % 7;

/// The server keeps `repeatDays` as UTC weekdays of the task's time (it never knows the phone's time zone, and the
/// time of day stays fixed in UTC, so the shift is constant). These two convert the user's local choice to that form
/// and back. [due] is any occurrence of the task.
List<int> localToUtcDays(Iterable<int> localDays, DateTime due) {
  final shift = _wd0(due.toUtc()) - _wd0(due.toLocal());
  return ({for (final d in localDays) (d + shift) % 7}.toList()..sort());
}

Set<int> utcToLocalDays(Iterable<int> utcDays, DateTime due) {
  final shift = _wd0(due.toLocal()) - _wd0(due.toUtc());
  return {for (final d in utcDays) (d + shift) % 7};
}

/// Next occurrence of a repeating task — the same arithmetic as the server (backend task.service `advance`),
/// done in UTC. [days] is used by 'weekdays' (UTC weekdays, see [localToUtcDays]).
DateTime advanceRepeat(DateTime d, String repeat, [List<int> days = const []]) {
  final u = d.toUtc();
  DateTime at(int year, int month, int day) => DateTime.utc(
    year,
    month,
    day,
    u.hour,
    u.minute,
    u.second,
    u.millisecond,
  ).toLocal();
  switch (repeat) {
    case 'daily':
      return at(u.year, u.month, u.day + 1);
    case 'weekly':
      return at(u.year, u.month, u.day + 7);
    case 'weekdays':
      final wanted = days.where((x) => x >= 0 && x <= 6).toSet();
      if (wanted.isEmpty) return at(u.year, u.month, u.day + 7);
      for (var step = 1; step <= 7; step++) {
        final next = DateTime.utc(u.year, u.month, u.day + step);
        if (wanted.contains(_wd0(next))) {
          return at(u.year, u.month, u.day + step);
        }
      }
      return at(u.year, u.month, u.day + 7);
    case 'monthly':
      final lastOfNext = DateTime.utc(
        u.year,
        u.month + 2,
        0,
      ).day; // Jan 31 -> Feb 28/29
      return at(u.year, u.month + 1, u.day < lastOfNext ? u.day : lastOfNext);
    case 'yearly':
      final lastOfMonth = DateTime.utc(
        u.year + 1,
        u.month + 1,
        0,
      ).day; // Feb 29 -> Feb 28
      return at(u.year + 1, u.month, u.day < lastOfMonth ? u.day : lastOfMonth);
  }
  return d;
}

/// The first occurrence after [due] that is still in the future (occurrences already past are skipped,
/// exactly like the server does when it creates the next task).
DateTime nextOccurrence(
  DateTime due,
  String repeat,
  DateTime now, [
  List<int> days = const [],
]) {
  var next = advanceRepeat(due, repeat, days);
  while (!next.isAfter(now)) {
    next = advanceRepeat(next, repeat, days);
  }
  return next;
}

/// The next [count] occurrences after [due] that are after [now] (used to keep alarms ringing for a repeating task
/// even when the app is not opened and the current one is never ticked off).
List<DateTime> upcomingOccurrences(
  DateTime due,
  String repeat,
  DateTime now, {
  List<int> days = const [],
  int count = 3,
  Duration within = const Duration(days: 8),
}) {
  if (repeat == 'none' || !kRepeatKinds.contains(repeat)) return const [];
  final out = <DateTime>[];
  final limit = now.add(within);
  var next = nextOccurrence(due, repeat, now, days);
  while (out.length < count && !next.isAfter(limit)) {
    out.add(next);
    next = advanceRepeat(next, repeat, days);
  }
  return out;
}

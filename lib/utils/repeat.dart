/// Next occurrence of a repeating task — the same arithmetic as the server (backend task.service `advance`),
/// done in UTC. [repeat] is 'daily' | 'weekly' | 'monthly'.
DateTime advanceRepeat(DateTime d, String repeat) {
  final u = d.toUtc();
  switch (repeat) {
    case 'daily':
      return DateTime.utc(
        u.year,
        u.month,
        u.day + 1,
        u.hour,
        u.minute,
        u.second,
        u.millisecond,
      ).toLocal();
    case 'weekly':
      return DateTime.utc(
        u.year,
        u.month,
        u.day + 7,
        u.hour,
        u.minute,
        u.second,
        u.millisecond,
      ).toLocal();
    case 'monthly':
      final lastOfNext = DateTime.utc(
        u.year,
        u.month + 2,
        0,
      ).day; // Jan 31 -> Feb 28/29
      final day = u.day < lastOfNext ? u.day : lastOfNext;
      return DateTime.utc(
        u.year,
        u.month + 1,
        day,
        u.hour,
        u.minute,
        u.second,
        u.millisecond,
      ).toLocal();
  }
  return d;
}

/// The first occurrence after [due] that is still in the future (occurrences already past are skipped,
/// exactly like the server does when it creates the next task).
DateTime nextOccurrence(DateTime due, String repeat, DateTime now) {
  var next = advanceRepeat(due, repeat);
  while (!next.isAfter(now)) {
    next = advanceRepeat(next, repeat);
  }
  return next;
}

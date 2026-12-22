import '../models/models.dart';

/// How close two pending tasks may sit before the form warns about a clash: strictly less than this
/// (a task exactly 15 minutes away is fine, so "+15 min" clears a same-time clash). Same rule as the web app.
const kClashWindow = Duration(minutes: 15);

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// Occurrences of one repeating series: same title (trimmed, case-insensitive) and the same repeat value.
bool sameSeries(Task a, Task b) =>
    a.repeat != 'none' &&
    a.repeat == b.repeat &&
    a.title.trim().toLowerCase() == b.title.trim().toLowerCase();

/// Other pending tasks on the same day less than [kClashWindow] from [due], nearest first.
/// [editing] (the task being edited) never clashes with itself, nor with other occurrences of its own repeat series.
List<Task> clashingTasks(Iterable<Task> tasks, DateTime due, {Task? editing}) {
  final out = [
    for (final t in tasks)
      if (!t.completed &&
          t.id != editing?.id &&
          _sameDay(t.dueAt, due) &&
          t.dueAt.difference(due).abs() < kClashWindow &&
          (editing == null || !sameSeries(editing, t)))
        t,
  ];
  out.sort(
    (a, b) =>
        a.dueAt.difference(due).abs().compareTo(b.dueAt.difference(due).abs()),
  );
  return out;
}

/// True when another pending task is due at exactly the same minute as [t] (the "একই সময়ে" chip).
bool hasSameMinuteClash(Task t, Iterable<Task> tasks) {
  if (t.completed) return false;
  final d = t.dueAt;
  return tasks.any(
    (x) =>
        !x.completed &&
        x.id != t.id &&
        x.dueAt.year == d.year &&
        x.dueAt.month == d.month &&
        x.dueAt.day == d.day &&
        x.dueAt.hour == d.hour &&
        x.dueAt.minute == d.minute,
  );
}

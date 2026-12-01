// Pure rules for the Goals page — no widgets, so they are unit-testable.
import '../models/models.dart';
import 'dates.dart';
import '../l10n/lang.dart';

enum DeadlineTone { far, today, overdue }

/// "30 days left" / "Due today" / "Overdue by 3 days".
class GoalDeadline {
  const GoalDeadline(this.label, this.tone);
  final String label;
  final DeadlineTone tone;
}

/// The relative wording for a goal's target date (calendar days, DST-safe). Null when the goal has no target date.
GoalDeadline? goalDeadline(DateTime? target, DateTime now) {
  if (target == null) return null;
  final d = dayDiff(target, now);
  if (d < 0) {
    return GoalDeadline(
      tr(
        'Overdue by ${-d} day${d == -1 ? '' : 's'}',
        '${n(-d)} দিন পেরিয়ে গেছে',
      ),
      DeadlineTone.overdue,
    );
  }
  if (d == 0) {
    return GoalDeadline(tr('Due today', 'আজ শেষ দিন'), DeadlineTone.today);
  }
  if (d == 1) {
    return GoalDeadline(tr('Due tomorrow', 'কাল শেষ দিন'), DeadlineTone.far);
  }
  return GoalDeadline(tr('$d days left', '${n(d)} দিন বাকি'), DeadlineTone.far);
}

/// A goal is achieved when it has tasks and every one is done.
bool isAchieved(Goal g) => g.total > 0 && g.progress >= 100;

class GoalSections {
  const GoalSections(this.inProgress, this.achieved);
  final List<Goal> inProgress;
  final List<Goal> achieved;
}

/// Splits goals into "In progress" and "Achieved".
/// In progress: nearest target date first (goals without a date last), then newest first (the list is newest-first).
/// Achieved: newest first.
GoalSections splitGoals(List<Goal> goals) {
  final indexed = [for (var i = 0; i < goals.length; i++) (i, goals[i])];
  final progress = indexed.where((e) => !isAchieved(e.$2)).toList()
    ..sort((a, b) {
      final ta = a.$2.targetDate, tb = b.$2.targetDate;
      if (ta != null && tb != null) {
        final c = dateOnly(ta).compareTo(dateOnly(tb));
        if (c != 0) return c;
      } else if (ta != null) {
        return -1;
      } else if (tb != null) {
        return 1;
      }
      return a.$1.compareTo(b.$1);
    });
  return GoalSections(
    [for (final e in progress) e.$2],
    [for (final e in indexed.where((e) => isAchieved(e.$2))) e.$2],
  );
}

/// Average progress (0-100, rounded) of the given goals; 0 when there are none.
int averageProgress(Iterable<Goal> goals) {
  final list = goals.toList();
  if (list.isEmpty) return 0;
  return (list.fold<int>(0, (s, g) => s + g.progress) / list.length).round();
}

/// Totals across ALL goals, for the overview hero.
class GoalTotals {
  const GoalTotals({
    required this.goals,
    required this.inProgress,
    required this.done,
    required this.pending,
    required this.missed,
  });
  final int goals, inProgress, done, pending, missed;
}

GoalTotals goalTotals(List<Goal> goals) {
  final sections = splitGoals(goals);
  return GoalTotals(
    goals: goals.length,
    inProgress: sections.inProgress.length,
    done: goals.fold(0, (s, g) => s + g.completed),
    pending: goals.fold(0, (s, g) => s + g.pending),
    missed: goals.fold(0, (s, g) => s + g.missed),
  );
}

/// "3 goals · 2 in progress" / "1 goal · 1 in progress".
String goalsHeadline(GoalTotals t) {
  if (t.goals == 0) return tr('Set your first goal', 'প্রথম লক্ষ্য ঠিক করুন');
  return tr(
    '${t.goals} goal${t.goals == 1 ? '' : 's'} · ${t.inProgress} in progress',
    '${n(t.goals)}টি লক্ষ্য · ${n(t.inProgress)}টি চলছে',
  );
}

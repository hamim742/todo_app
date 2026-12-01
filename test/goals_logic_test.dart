import 'package:app/models/models.dart';
import 'package:app/utils/goals_logic.dart';
import 'package:flutter_test/flutter_test.dart';

Goal goal(
  String id, {
  int completed = 0,
  int pending = 0,
  int missed = 0,
  DateTime? target,
  String? title,
}) {
  final total = completed + pending + missed;
  return Goal(
    id: id,
    title: title ?? id,
    total: total,
    completed: completed,
    pending: pending,
    missed: missed,
    progress: total == 0 ? 0 : (completed / total * 100).round(),
    targetDate: target,
  );
}

void main() {
  final now = DateTime(2026, 12, 1, 15, 30);

  group('goalDeadline', () {
    test(
      'no target date -> null',
      () => expect(goalDeadline(null, now), isNull),
    );

    test('days left', () {
      final d = goalDeadline(DateTime(2026, 12, 31), now)!;
      expect(d.label, '30 days left');
      expect(d.tone, DeadlineTone.far);
      expect(goalDeadline(DateTime(2026, 12, 3), now)!.label, '2 days left');
    });

    test(
      'tomorrow / today use their own wording (whatever the time of day)',
      () {
        expect(
          goalDeadline(DateTime(2026, 12, 2, 0, 5), now)!.label,
          'Due tomorrow',
        );
        final t = goalDeadline(DateTime(2026, 12, 1, 8), now)!;
        expect(t.label, 'Due today');
        expect(t.tone, DeadlineTone.today);
        expect(
          goalDeadline(DateTime(2026, 12, 1, 23, 59), now)!.label,
          'Due today',
        );
      },
    );

    test('overdue counts whole calendar days, singular for one', () {
      final one = goalDeadline(DateTime(2026, 11, 30, 23, 59), now)!;
      expect(one.label, 'Overdue by 1 day');
      expect(one.tone, DeadlineTone.overdue);
      expect(
        goalDeadline(DateTime(2026, 11, 28), now)!.label,
        'Overdue by 3 days',
      );
    });

    test('works across a month and a year boundary', () {
      expect(
        goalDeadline(DateTime(2027, 1, 5), DateTime(2026, 12, 30))!.label,
        '6 days left',
      );
      expect(
        goalDeadline(DateTime(2026, 12, 29), DateTime(2027, 1, 2))!.label,
        'Overdue by 4 days',
      );
    });
  });

  group('isAchieved', () {
    test('needs tasks and every one done', () {
      expect(isAchieved(goal('a', completed: 3)), isTrue);
      expect(isAchieved(goal('b', completed: 2, pending: 1)), isFalse);
      expect(
        isAchieved(goal('c')),
        isFalse,
        reason: 'no tasks yet is not "achieved"',
      );
      expect(isAchieved(goal('d', completed: 1, missed: 1)), isFalse);
    });
  });

  group('splitGoals', () {
    test('achieved goals go to their own list; the rest are in progress', () {
      final s = splitGoals([
        goal('a', completed: 2),
        goal('b', pending: 1),
        goal('c'),
      ]);
      expect(s.achieved.map((g) => g.id), ['a']);
      expect(s.inProgress.map((g) => g.id), ['b', 'c']);
    });

    test('in progress: nearest target first, dated before undated, ties keep newest-first order', () {
      final s = splitGoals([
        goal('undated-new', pending: 1),
        goal('far', pending: 1, target: DateTime(2027, 3, 1)),
        goal('near', pending: 1, target: DateTime(2026, 12, 5, 9)),
        goal(
          'same-day-later-list',
          pending: 1,
          target: DateTime(2026, 12, 5, 20),
        ),
        goal('undated-old', pending: 1),
        goal('overdue', pending: 1, target: DateTime(2026, 11, 20)),
      ]);
      expect(s.inProgress.map((g) => g.id), [
        'overdue',
        'near',
        'same-day-later-list',
        'far',
        'undated-new',
        'undated-old',
      ]);
    });

    test('achieved keep the newest-first order they came in', () {
      final s = splitGoals([goal('x', completed: 1), goal('y', completed: 2)]);
      expect(s.achieved.map((g) => g.id), ['x', 'y']);
    });

    test('empty list', () {
      final s = splitGoals(const []);
      expect(s.inProgress, isEmpty);
      expect(s.achieved, isEmpty);
    });
  });

  group('averageProgress', () {
    test('mean of the goals, rounded; goals without tasks count as 0', () {
      expect(
        averageProgress([goal('a', completed: 1, pending: 1), goal('b')]),
        25,
      );
      expect(averageProgress([goal('a', completed: 1, pending: 2)]), 33);
      expect(
        averageProgress([
          goal('a', completed: 2, pending: 1),
          goal('b', completed: 1, pending: 2),
        ]),
        50,
      ); // 67 & 33
    });
    test('no goals -> 0', () => expect(averageProgress(const []), 0));
  });

  group('goalTotals + headline', () {
    test('sums tasks over ALL goals, counts in-progress goals', () {
      final t = goalTotals([
        goal('a', completed: 2, pending: 1, missed: 1),
        goal('b', completed: 3),
        goal('c', pending: 2),
      ]);
      expect(t.goals, 3);
      expect(t.inProgress, 2);
      expect(t.done, 5);
      expect(t.pending, 3);
      expect(t.missed, 1);
      expect(goalsHeadline(t), '3 goals · 2 in progress');
    });
    test('singular and empty wording', () {
      expect(
        goalsHeadline(goalTotals([goal('a', pending: 1)])),
        '1 goal · 1 in progress',
      );
      expect(goalsHeadline(goalTotals(const [])), 'Set your first goal');
    });
  });

  test('Goal.copyWith: keep, change and clear the target date', () {
    final g = goal('a', target: DateTime(2026, 12, 31), title: 'Old');
    expect(g.copyWith(title: 'New').targetDate, DateTime(2026, 12, 31));
    expect(g.copyWith(title: 'New').title, 'New');
    expect(
      g.copyWith(targetDate: DateTime(2027, 1, 1)).targetDate,
      DateTime(2027, 1, 1),
    );
    expect(g.copyWith(clearTarget: true).targetDate, isNull);
    expect(
      g.copyWith(title: 'x').completed,
      g.completed,
      reason: 'stats are untouched',
    );
  });
}

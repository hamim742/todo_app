import 'package:app/models/models.dart';
import 'package:app/utils/completed_stats.dart';
import 'package:flutter_test/flutter_test.dart';

Task t(
  String id, {
  required DateTime due,
  DateTime? done,
  bool completed = true,
}) => Task(
  id: id,
  title: id,
  dueAt: due,
  remindBefore: 0,
  priority: 'medium',
  completed: completed,
  completedAt: done,
);

void main() {
  // Wed 2026-12-02 15:00 local
  final now = DateTime(2026, 12, 2, 15);
  DateTime at(int dayOffset, [int h = 10, int m = 0]) =>
      DateTime(2026, 12, 2 + dayOffset, h, m);

  group('on time / late', () {
    test('exactly on time counts as on time', () {
      final x = t('a', due: at(0, 10), done: at(0, 10));
      expect(isOnTime(x), isTrue);
      expect(lateBy(x), isNull);
    });
    test('one minute late is late', () {
      final x = t('a', due: at(0, 10), done: at(0, 10, 1));
      expect(isOnTime(x), isFalse);
      expect(lateBy(x), const Duration(minutes: 1));
    });
    test('completedAt null falls back to the deadline (on time)', () {
      final x = t('a', due: at(-1, 9));
      expect(completionTime(x), at(-1, 9));
      expect(isOnTime(x), isTrue);
    });
    test('late label units', () {
      expect(lateLabel(const Duration(seconds: 20)), 'Late by 1 min');
      expect(lateLabel(const Duration(minutes: 25)), 'Late by 25 min');
      expect(lateLabel(const Duration(minutes: 59)), 'Late by 59 min');
      expect(lateLabel(const Duration(hours: 2, minutes: 30)), 'Late by 2 h');
      expect(lateLabel(const Duration(hours: 23)), 'Late by 23 h');
      expect(lateLabel(const Duration(hours: 24)), 'Late by 1 d');
      expect(lateLabel(const Duration(days: 3, hours: 5)), 'Late by 3 d');
    });
  });

  group('computeStats', () {
    test('no completions', () {
      final s = computeStats([t('p', due: at(1), completed: false)], now);
      expect(s.doneTotal, 0);
      expect(s.doneToday, 0);
      expect(s.doneThisWeek, 0);
      expect(s.streak, 0);
      expect(s.onTimeRate, isNull);
      expect(s.last7.map((d) => d.count), everyElement(0));
      expect(s.last7.length, 7);
    });

    test('counts today / week / total and ignores pending tasks', () {
      final tasks = [
        t('a', due: at(0, 9), done: at(0, 9)),
        t('b', due: at(0, 12), done: at(0, 13)), // late
        t('c', due: at(-3), done: at(-3)),
        t('d', due: at(-6), done: at(-6)), // still inside the last 7 days
        t('e', due: at(-7), done: at(-7)), // 8th day back: out of the week
        t('f', due: at(1), completed: false),
      ];
      final s = computeStats(tasks, now);
      expect(s.doneTotal, 5);
      expect(s.doneToday, 2);
      expect(s.doneThisWeek, 4);
      expect(s.onTimeRate, 80); // 4 of 5 on time
    });

    test('last7 is oldest → today with weekday initials', () {
      final s = computeStats([
        t('a', due: at(0), done: at(0)),
        t('b', due: at(-6), done: at(-6)),
        t('c', due: at(-6), done: at(-6)),
      ], now);
      expect(s.last7.first.date, DateTime(2026, 11, 26));
      expect(s.last7.last.date, DateTime(2026, 12, 2));
      expect(s.last7.first.count, 2);
      expect(s.last7.last.count, 1);
      expect(
        s.last7.map((d) => d.label).join(),
        'TFSSMTW',
      ); // Thu Fri Sat Sun Mon Tue Wed
    });

    test('streak counts consecutive days ending today', () {
      final tasks = [
        for (var i = 0; i < 4; i++) t('d$i', due: at(-i), done: at(-i)),
      ];
      expect(computeStats(tasks, now).streak, 4);
    });

    test(
      'streak is not broken while today is still empty (counts from yesterday)',
      () {
        final tasks = [
          t('y', due: at(-1), done: at(-1)),
          t('y2', due: at(-2), done: at(-2)),
        ];
        expect(computeStats(tasks, now).streak, 2);
      },
    );

    test('a gap ends the streak', () {
      final tasks = [
        t('a', due: at(0), done: at(0)),
        t('b', due: at(-1), done: at(-1)),
        t('c', due: at(-3), done: at(-3)),
      ];
      expect(computeStats(tasks, now).streak, 2);
    });

    test('nothing today or yesterday means no streak', () {
      expect(computeStats([t('a', due: at(-2), done: at(-2))], now).streak, 0);
    });

    test('streak crosses a month and year boundary', () {
      final jan2 = DateTime(2027, 1, 2, 12);
      final tasks = [
        t('a', due: DateTime(2027, 1, 2, 9), done: DateTime(2027, 1, 2, 9)),
        t('b', due: DateTime(2027, 1, 1, 9), done: DateTime(2027, 1, 1, 9)),
        t('c', due: DateTime(2026, 12, 31, 9), done: DateTime(2026, 12, 31, 9)),
        t('d', due: DateTime(2026, 12, 30, 9), done: DateTime(2026, 12, 30, 9)),
      ];
      final s = computeStats(tasks, jan2);
      expect(s.streak, 4);
      expect(s.last7.first.date, DateTime(2026, 12, 27));
    });

    test('multiple completions on one day count once for the streak', () {
      final tasks = [
        for (var i = 0; i < 5; i++) t('x$i', due: at(0), done: at(0, 8 + i)),
      ];
      final s = computeStats(tasks, now);
      expect(s.streak, 1);
      expect(s.doneToday, 5);
    });

    test('completedAt null uses the deadline day for the stats', () {
      final s = computeStats([t('a', due: at(0, 9))], now);
      expect(s.doneToday, 1);
      expect(s.streak, 1);
    });
  });

  group('filters', () {
    final tasks = [
      t('today-ontime', due: at(0, 12), done: at(0, 11)),
      t('today-late', due: at(0, 8), done: at(0, 14)),
      t('old-ontime', due: at(-10), done: at(-10)),
      t('old-late', due: at(-9, 9), done: at(-9, 12)),
      t('pending', due: at(1), completed: false),
    ];
    List<String> ids(CompletedFilter f) =>
        applyFilter(tasks, f, now).map((e) => e.id).toList();

    test(
      'all (completed only)',
      () => expect(ids(CompletedFilter.all).length, 4),
    );
    test(
      'this week',
      () => expect(ids(CompletedFilter.week), ['today-ontime', 'today-late']),
    );
    test(
      'on time',
      () => expect(ids(CompletedFilter.onTime), ['today-ontime', 'old-ontime']),
    );
    test(
      'late',
      () => expect(ids(CompletedFilter.late), ['today-late', 'old-late']),
    );
    test('counts', () {
      final c = filterCounts(tasks, now);
      expect(c[CompletedFilter.all], 4);
      expect(c[CompletedFilter.week], 2);
      expect(c[CompletedFilter.onTime], 2);
      expect(c[CompletedFilter.late], 2);
    });
    test('labels', () => expect(CompletedFilter.onTime.label, 'On time'));
  });

  group('groupByCompletionDay', () {
    test('labels, order and counts', () {
      final tasks = [
        t('old', due: at(-5), done: at(-5, 9)), // Fri, Nov 27
        t('y', due: at(-1), done: at(-1, 18)),
        t('a', due: at(0), done: at(0, 8)),
        t('b', due: at(0), done: at(0, 13)),
        t('pending', due: at(0), completed: false),
      ];
      final g = groupByCompletionDay(tasks, now);
      expect(g.map((e) => e.label).toList(), [
        'Today',
        'Yesterday',
        'Fri, Nov 27',
      ]);
      expect(g.map((e) => e.count).toList(), [2, 1, 1]);
      expect(g.first.tasks.map((e) => e.id).toList(), [
        'b',
        'a',
      ]); // newest first inside a day
    });
    test('empty', () => expect(groupByCompletionDay(const [], now), isEmpty));
    test('groups by the day it was finished, not the deadline', () {
      final g = groupByCompletionDay([
        t('late-night', due: at(-1, 23), done: at(0, 1)),
      ], now);
      expect(g.single.label, 'Today');
    });
  });

  test('Task.fromJson parses completedAt (and null)', () {
    final base = {
      'id': '1',
      'title': 'x',
      'dueAt': '2026-12-02T10:00:00.000Z',
      'status': 'completed',
    };
    expect(Task.fromJson(base).completedAt, isNull);
    expect(
      Task.fromJson({...base, 'completedAt': '2026-12-02T11:00:00.000Z'})
          .completedAt,
      DateTime.utc(2026, 12, 2, 11).toLocal(),
    );
  });

  test('copyWith sets and clears completedAt', () {
    final x = t('a', due: at(0));
    final done = x.copyWith(completed: true, completedAt: at(0, 5));
    expect(done.completedAt, at(0, 5));
    expect(
      done.copyWith(completed: false, clearCompletedAt: true).completedAt,
      isNull,
    );
  });
}

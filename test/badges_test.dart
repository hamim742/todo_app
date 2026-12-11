import 'package:app/models/models.dart';
import 'package:app/utils/badges.dart';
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
  final now = DateTime(2026, 12, 10, 15);
  DateTime day(int off, [int h = 10, int m = 0]) =>
      DateTime(2026, 12, 10 + off, h, m);
  // a task finished on time on [off] (due 2 h after it was finished)
  Task onTime(String id, int off, [int h = 10]) =>
      t(id, due: day(off, h + 2), done: day(off, h));
  BadgeStatus get(BadgeReport r, String id) =>
      r.items.firstWhere((b) => b.def.id == id);

  test('catalogue ids are unique and targets grow within a metric', () {
    expect(kBadges.map((b) => b.id).toSet().length, kBadges.length);
    for (final m in BadgeMetric.values) {
      final ts = kBadges
          .where((b) => b.metric == m)
          .map((b) => b.target)
          .toList();
      expect([...ts]..sort(), ts, reason: '$m');
    }
  });

  test('no tasks: nothing earned, no crash', () {
    final r = computeBadges(const [], now);
    expect(r.earnedCount, 0);
    expect(r.bestStreak, 0);
    expect(r.highlights, isEmpty);
    expect(r.next, isNotNull);
  });

  test('first task earns "first step" only', () {
    final r = computeBadges([onTime('a', 0)], now);
    expect(get(r, 'done-1').earned, isTrue);
    expect(get(r, 'done-10').earned, isFalse);
    expect(get(r, 'streak-3').earned, isFalse);
    expect(get(r, 'done-10').current, 1);
  });

  test('streak badges: 7 consecutive days, a gap resets the run', () {
    final week = [for (var i = 0; i < 7; i++) onTime('d$i', -i)];
    final r = computeBadges(week, now);
    expect(r.bestStreak, 7);
    expect(get(r, 'streak-3').earned, isTrue);
    expect(get(r, 'streak-7').earned, isTrue);
    expect(get(r, 'streak-14').earned, isFalse);
    expect(r.currentStreak, 7);

    // 3 days, gap, 2 days: best run is 3
    final gap = [
      onTime('a', 0),
      onTime('b', -1),
      onTime('c', -2),
      onTime('d', -4),
      onTime('e', -5),
    ];
    expect(computeBadges(gap, now).bestStreak, 3);
  });

  test('streak survives a month boundary and DST-free calendar maths', () {
    final tasks = [
      t('a', due: DateTime(2026, 11, 30, 12), done: DateTime(2026, 11, 30, 9)),
      t('b', due: DateTime(2026, 12, 1, 12), done: DateTime(2026, 12, 1, 9)),
      t('c', due: DateTime(2026, 12, 2, 12), done: DateTime(2026, 12, 2, 9)),
    ];
    expect(computeBadgeMetrics(tasks)[BadgeMetric.bestStreak], 3);
  });

  test(
    'on-time run breaks on a late task; late tasks do not count as on time',
    () {
      final tasks = [
        for (var i = 0; i < 5; i++) onTime('ok$i', -10, 6 + i),
        t('late', due: day(-9, 8), done: day(-9, 9)),
        for (var i = 0; i < 3; i++) onTime('ok2$i', -8, 6 + i),
      ];
      final m = computeBadgeMetrics(tasks);
      expect(m[BadgeMetric.onTimeRun], 5);
      expect(m[BadgeMetric.onTimeTotal], 8);
      expect(m[BadgeMetric.doneTotal], 9);
    },
  );

  test('perfect day needs 3+ tasks, all on time; one late spoils it', () {
    final good = [for (var i = 0; i < 3; i++) onTime('g$i', -1, 8 + i)];
    expect(computeBadgeMetrics(good)[BadgeMetric.perfectDays], 1);
    final spoiled = [...good, t('l', due: day(-1, 7), done: day(-1, 20))];
    expect(computeBadgeMetrics(spoiled)[BadgeMetric.perfectDays], 0);
    final two = [onTime('a', -1), onTime('b', -1, 12)];
    expect(computeBadgeMetrics(two)[BadgeMetric.perfectDays], 0);
  });

  test('"ahead" needs a real completion time 30+ min before the deadline', () {
    final early = t('e', due: day(0, 12), done: day(0, 11, 20));
    final close = t('c', due: day(0, 12), done: day(0, 11, 40));
    final unknown = t('u', due: day(0, 12)); // no completedAt
    final m = computeBadgeMetrics([early, close, unknown]);
    expect(m[BadgeMetric.aheadTotal], 1);
  });

  test('best day counts tasks finished in one day', () {
    final tasks = [for (var i = 0; i < 5; i++) onTime('x$i', -2, 6 + i)];
    expect(computeBadgeMetrics(tasks)[BadgeMetric.bestDay], 5);
    expect(get(computeBadges(tasks, now), 'day-5').earned, isTrue);
  });

  test('pending tasks never count', () {
    final r = computeBadges([t('p', due: day(0), completed: false)], now);
    expect(r.earnedCount, 0);
  });

  test('remembered badges stay earned after the tasks are gone', () {
    final r = computeBadges(
      const [],
      now,
      earnedBefore: {'streak-7': DateTime(2026, 12, 1)},
    );
    final b = get(r, 'streak-7');
    expect(b.earned, isTrue);
    expect(b.earnedAt, DateTime(2026, 12, 1));
    expect(b.progress, 1);
  });

  test('highlights: best tier per category; next = closest unearned', () {
    final week = [for (var i = 0; i < 7; i++) onTime('d$i', -i)];
    final r = computeBadges(week, now);
    final hi = r.highlights.map((b) => b.def.id).toList();
    expect(hi, contains('streak-7'));
    expect(hi, isNot(contains('streak-3')));
    expect(r.next, isNotNull);
    expect(r.next!.earned, isFalse);
  });
}

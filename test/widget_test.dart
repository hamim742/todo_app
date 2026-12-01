import 'package:app/models/models.dart';
import 'package:app/utils/dates.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Task make({required DateTime due, bool completed = false, String? repeat}) =>
      Task.fromJson({
        'id': '1',
        'title': 't',
        'dueAt': due.toUtc().toIso8601String(),
        'remindBefore': 10,
        'status': completed ? 'completed' : 'pending',
        'repeat': ?repeat,
      });

  group('Task model', () {
    test('pending task in the past is missed', () {
      expect(
        make(due: DateTime.now().subtract(const Duration(hours: 1))).isMissed,
        isTrue,
      );
    });

    test('completed or future task is not missed', () {
      expect(
        make(
          due: DateTime.now().subtract(const Duration(hours: 1)),
          completed: true,
        ).isMissed,
        isFalse,
      );
      expect(
        make(due: DateTime.now().add(const Duration(hours: 1))).isMissed,
        isFalse,
      );
    });

    test('ringAt is remindBefore minutes before dueAt', () {
      final due = DateTime.now().add(const Duration(hours: 2));
      expect(due.difference(make(due: due).ringAt).inMinutes, 10);
    });

    test('repeat defaults to none and parses when present', () {
      final due = DateTime.now();
      expect(make(due: due).repeat, 'none');
      expect(make(due: due, repeat: 'weekly').repeat, 'weekly');
    });

    test('copyWith only changes completed', () {
      final t = make(
        due: DateTime.now().add(const Duration(hours: 1)),
        repeat: 'daily',
      );
      final c = t.copyWith(completed: true);
      expect(c.completed, isTrue);
      expect(c.id, t.id);
      expect(c.repeat, 'daily');
      expect(c.dueAt, t.dueAt);
      expect(t.completed, isFalse);
    });
  });

  group('day rules', () {
    final now = DateTime(2026, 11, 29, 15, 30); // Sunday afternoon

    test('dayDiff counts calendar days, not 24h blocks', () {
      expect(dayDiff(DateTime(2026, 11, 29, 0, 1), now), 0);
      expect(dayDiff(DateTime(2026, 11, 29, 23, 59), now), 0);
      expect(
        dayDiff(DateTime(2026, 11, 30, 0, 1), now),
        1,
      ); // < 24h away but already tomorrow
      expect(dayDiff(DateTime(2026, 11, 28, 23, 59), now), -1);
      expect(dayDiff(DateTime(2026, 12, 6, 9), now), 7);
    });

    test('isFutureDay: only days after today are locked', () {
      expect(isFutureDay(DateTime(2026, 11, 29, 23, 59), now), isFalse);
      expect(
        isFutureDay(DateTime(2026, 11, 29, 8), now),
        isFalse,
      ); // earlier today (missed) can be completed
      expect(isFutureDay(DateTime(2026, 11, 20, 8), now), isFalse);
      expect(isFutureDay(DateTime(2026, 11, 30, 0, 5), now), isTrue);
    });

    test('isFutureDay handles month and year boundaries', () {
      expect(
        isFutureDay(DateTime(2027, 1, 1, 0, 1), DateTime(2026, 12, 31, 23, 0)),
        isTrue,
      );
      expect(
        isFutureDay(
          DateTime(2026, 12, 31, 23, 59),
          DateTime(2026, 12, 31, 0, 0),
        ),
        isFalse,
      );
    });

    test('relativeDay / dueLabel', () {
      expect(relativeDay(DateTime(2026, 11, 29, 9), now), 'Today');
      expect(relativeDay(DateTime(2026, 11, 30, 9), now), 'Tomorrow');
      expect(relativeDay(DateTime(2026, 11, 28, 9), now), 'Yesterday');
      expect(relativeDay(DateTime(2026, 12, 2, 9), now), 'Wed, Dec 2');
      expect(
        dueLabel(DateTime(2026, 11, 29, 17), now),
        startsWith('Today · 5:00'),
      );
      expect(
        dueLabel(DateTime(2026, 11, 30, 9, 5), now),
        startsWith('Tomorrow · 9:05'),
      );
    });

    test('sectionFor', () {
      expect(
        sectionFor(DateTime(2026, 11, 29, 8), missed: true, now: now),
        DaySection.overdue,
      );
      expect(
        sectionFor(DateTime(2026, 11, 29, 18), missed: false, now: now),
        DaySection.today,
      );
      expect(
        sectionFor(DateTime(2026, 11, 30, 9), missed: false, now: now),
        DaySection.tomorrow,
      );
      expect(
        sectionFor(DateTime(2026, 12, 5, 9), missed: false, now: now),
        DaySection.later,
      );
    });

    test('completeOnLabel names the day', () {
      expect(
        completeOnLabel(DateTime(2026, 11, 30, 9)),
        'You can complete this on Mon, Nov 30',
      );
    });

    test('greeting by hour', () {
      expect(greeting(DateTime(2026, 1, 1, 8)), 'Good morning');
      expect(greeting(DateTime(2026, 1, 1, 14)), 'Good afternoon');
      expect(greeting(DateTime(2026, 1, 1, 19)), 'Good evening');
      expect(greeting(DateTime(2026, 1, 1, 23)), 'Good night');
    });
  });
}

import 'package:app/models/models.dart';
import 'package:app/services/notification_service.dart';
import 'package:app/services/snooze.dart';
import 'package:app/utils/repeat.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Task task(
  String id,
  DateTime due, {
  int remind = 0,
  String repeat = 'none',
  List<int> days = const [],
  bool done = false,
  DateTime? snoozed,
  String? title,
}) => Task(
  id: id,
  title: title ?? 'Medicine',
  dueAt: due,
  remindBefore: remind,
  priority: 'medium',
  completed: done,
  repeat: repeat,
  repeatDays: days,
  snoozedUntil: snoozed,
);

void main() {
  final now = DateTime(2026, 12, 10, 9, 0);

  group('planTaskAlarms', () {
    test('a plain task rings once, at its time', () {
      final a = planTaskAlarms([task('a', DateTime(2026, 12, 10, 22))], now);
      expect(a, hasLength(1));
      expect(a.single.at, DateTime(2026, 12, 10, 22));
      expect(a.single.kind, AlarmKind.due);
    });

    test('an early reminder ALSO rings at the due time', () {
      final a = planTaskAlarms([
        task('a', DateTime(2026, 12, 10, 22), remind: 10),
      ], now);
      expect(a.map((x) => x.at), [
        DateTime(2026, 12, 10, 21, 50),
        DateTime(2026, 12, 10, 22),
      ]);
      expect(a.map((x) => x.kind), [AlarmKind.early, AlarmKind.due]);
      expect(a[0].id, isNot(a[1].id));
    });

    test('early time already passed: only the due ring is left', () {
      final a = planTaskAlarms([
        task('a', DateTime(2026, 12, 10, 9, 5), remind: 10),
      ], now);
      expect(a.single.kind, AlarmKind.due);
    });

    test('completed and past tasks do not ring', () {
      expect(
        planTaskAlarms([
          task('a', DateTime(2026, 12, 10, 22), done: true),
          task('b', DateTime(2026, 12, 9, 22)),
        ], now),
        isEmpty,
      );
    });

    test(
      'snoozed: rings at the snooze time, and still at a later due time',
      () {
        final a = planTaskAlarms([
          task(
            'a',
            DateTime(2026, 12, 10, 10),
            remind: 30,
            snoozed: DateTime(2026, 12, 10, 9, 40),
          ),
        ], now);
        expect(a.map((x) => x.kind), [AlarmKind.snoozed, AlarmKind.due]);
      },
    );

    test(
      'a daily task missed yesterday keeps ringing today and the next days',
      () {
        final a = planTaskAlarms([
          task('a', DateTime(2026, 12, 9, 22), repeat: 'daily'),
        ], now);
        expect(a.map((x) => x.at), [
          DateTime(2026, 12, 10, 22),
          DateTime(2026, 12, 11, 22),
          DateTime(2026, 12, 12, 22),
        ]);
        expect(a.map((x) => x.id).toSet(), hasLength(3));
      },
    );

    test('only the newest task of a series projects (no double rings)', () {
      final a = planTaskAlarms([
        task('old', DateTime(2026, 12, 9, 22), repeat: 'daily'),
        task('new', DateTime(2026, 12, 10, 22), repeat: 'daily'),
      ], now);
      expect(a.map((x) => x.at), [
        DateTime(2026, 12, 10, 22),
        DateTime(2026, 12, 11, 22),
        DateTime(2026, 12, 12, 22),
        DateTime(2026, 12, 13, 22),
      ]);
    });
  });

  group('repeat', () {
    test('yearly keeps the date; Feb 29 falls back to Feb 28', () {
      expect(
        advanceRepeat(DateTime.utc(2026, 3, 15, 4), 'yearly'),
        DateTime.utc(2027, 3, 15, 4).toLocal(),
      );
      expect(
        advanceRepeat(DateTime.utc(2028, 2, 29, 4), 'yearly'),
        DateTime.utc(2029, 2, 28, 4).toLocal(),
      );
    });

    test('weekdays: Sun/Tue/Thu (UTC days) steps to the next chosen day', () {
      // 2026-12-06 is a Sunday
      final sun = DateTime.utc(2026, 12, 6, 4);
      expect(
        advanceRepeat(sun, 'weekdays', [0, 2, 4]),
        DateTime.utc(2026, 12, 8, 4).toLocal(),
      );
      expect(
        advanceRepeat(DateTime.utc(2026, 12, 10, 4), 'weekdays', [0, 2, 4]),
        DateTime.utc(2026, 12, 13, 4).toLocal(),
      );
    });

    test('local ↔ UTC weekday conversion round-trips', () {
      final due = DateTime(
        2026,
        12,
        10,
        3,
        30,
      ); // early morning: UTC may be the day before
      final utc = localToUtcDays({0, 3, 6}, due);
      expect(utcToLocalDays(utc, due), {0, 3, 6});
    });
  });

  group('Done from the notification', () {
    test('parses only a done action with a task payload', () {
      final payload = snoozePayload(taskId: 't1', title: 'x', body: 'y');
      expect(parseDoneResponse(actionId: 'done', payload: payload), 't1');
      expect(
        parseDoneResponse(actionId: 'snooze:10', payload: payload),
        isNull,
      );
      expect(parseDoneResponse(actionId: 'done', payload: 'junk'), isNull);
    });

    test('pending ids are remembered once and handed over once', () async {
      SharedPreferences.setMockInitialValues({});
      final p = await SharedPreferences.getInstance();
      await addPendingDone(p, 'a');
      await addPendingDone(p, 'a');
      await addPendingDone(p, 'b');
      expect(await takePendingDone(p), ['a', 'b']);
      expect(await takePendingDone(p), isEmpty);
    });
  });
}

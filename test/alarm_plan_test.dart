import 'package:app/l10n/lang.dart';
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
  int after = 0,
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
  remindAfter: after,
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

  group('before / at / after', () {
    test('all three ring, each with its own id', () {
      final a = planTaskAlarms([
        task('a', DateTime(2026, 12, 10, 19), remind: 10, after: 10),
      ], now);
      expect(a.map((x) => x.kind), [
        AlarmKind.early,
        AlarmKind.due,
        AlarmKind.followUp,
      ]);
      expect(a.map((x) => x.at), [
        DateTime(2026, 12, 10, 18, 50),
        DateTime(2026, 12, 10, 19),
        DateTime(2026, 12, 10, 19, 10),
      ]);
      expect(a.map((x) => x.id).toSet(), hasLength(3));
      expect(a.map((x) => x.id).toSet(), taskNotificationIds('a').toSet());
    });

    test('no early reminder: at the time + follow-up, ids still unique', () {
      final a = planTaskAlarms([
        task('a', DateTime(2026, 12, 10, 19), after: 30),
      ], now);
      expect(a.map((x) => x.kind), [AlarmKind.due, AlarmKind.followUp]);
      expect(a[0].id, isNot(a[1].id));
      expect(a.map((x) => x.id), everyElement(isIn(taskNotificationIds('a'))));
    });

    test('follow-up off by default', () {
      final a = planTaskAlarms([task('a', DateTime(2026, 12, 10, 19))], now);
      expect(a.map((x) => x.kind), [AlarmKind.due]);
    });

    test('only while pending: a completed task has no follow-up', () {
      expect(
        planTaskAlarms([
          task('a', DateTime(2026, 12, 10, 19), after: 10, done: true),
        ], now),
        isEmpty,
      );
    });

    test('time just passed: the follow-up is still on its way', () {
      final a = planTaskAlarms([
        task('a', DateTime(2026, 12, 10, 8, 55), after: 10),
      ], now);
      expect(a.single.kind, AlarmKind.followUp);
      expect(a.single.at, DateTime(2026, 12, 10, 9, 5));
    });

    test('snoozed: no follow-up', () {
      final a = planTaskAlarms([
        task(
          'a',
          DateTime(2026, 12, 10, 8, 50),
          after: 30,
          snoozed: DateTime(2026, 12, 10, 9, 10),
        ),
      ], now);
      expect(a.map((x) => x.kind), [AlarmKind.snoozed]);
    });

    test('a repeating task gets a follow-up for every projected day', () {
      final a = planTaskAlarms([
        task('a', DateTime(2026, 12, 9, 22), repeat: 'daily', after: 15),
      ], now);
      expect(a.where((x) => x.kind == AlarmKind.followUp).map((x) => x.at), [
        DateTime(2026, 12, 10, 22, 15),
        DateTime(2026, 12, 11, 22, 15),
        DateTime(2026, 12, 12, 22, 15),
      ]);
      expect(a.map((x) => x.id).toSet(), hasLength(a.length));
    });
  });

  group('alarm texts', () {
    tearDown(() => appLang.value = AppLang.en);
    final due = DateTime(2026, 12, 10, 19);
    PlannedAlarm ring(AlarmKind k, {int remind = 10, int after = 10}) =>
        PlannedAlarm(
          id: 1,
          task: task('a', due, remind: remind, after: after),
          at: due,
          kind: k,
          occurrence: due,
        );

    test('English', () {
      appLang.value = AppLang.en;
      expect(ring(AlarmKind.early).body(), 'Starts at 7:00 PM — in 10 min');
      expect(
        ring(AlarmKind.early, remind: 60).body(),
        'Starts at 7:00 PM — in 1 hour',
      );
      expect(
        ring(AlarmKind.early, remind: 1440).body(),
        'Starts tomorrow at 7:00 PM',
      );
      expect(ring(AlarmKind.due).body(), "It's time — you can start now");
      expect(
        ring(AlarmKind.followUp).body(),
        '10 min past the start — have you started?',
      );
      expect(
        ring(AlarmKind.followUp, after: 60).body(),
        '1 hour past the start — have you started?',
      );
    });

    test('Bangla', () {
      appLang.value = AppLang.bn;
      expect(
        ring(AlarmKind.early).body(),
        'সন্ধ্যা ৭:০০-এ শুরু — আর ১০ মিনিট বাকি',
      );
      expect(
        ring(AlarmKind.early, remind: 60).body(),
        'সন্ধ্যা ৭:০০-এ শুরু — আর ১ ঘণ্টা বাকি',
      );
      expect(
        ring(AlarmKind.early, remind: 1440).body(),
        'আগামীকাল সন্ধ্যা ৭:০০-এ শুরু',
      );
      expect(ring(AlarmKind.due).body(), 'এখন সময় — কাজটা শুরু করতে পারেন');
      expect(
        ring(AlarmKind.followUp).body(),
        '১০ মিনিট পেরিয়ে গেছে — কাজটা শুরু করেছেন?',
      );
      expect(
        ring(AlarmKind.followUp, after: 60).body(),
        '১ ঘণ্টা পেরিয়ে গেছে — কাজটা শুরু করেছেন?',
      );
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

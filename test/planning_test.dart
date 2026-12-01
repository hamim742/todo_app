import 'dart:convert';

import 'package:app/models/models.dart';
import 'package:app/models/planning.dart';
import 'package:app/services/notification_service.dart' show notificationIdFor;
import 'package:app/services/planning.dart';
import 'package:flutter_test/flutter_test.dart';

Task task(String id, DateTime due, {bool done = false}) => Task(
  id: id,
  title: id,
  dueAt: due,
  remindBefore: 0,
  priority: 'medium',
  completed: done,
);

const on = PlanningSettings(
  enabled: true,
  hour: 21,
  minute: 0,
  windowMinutes: 30,
);

void main() {
  group('PlanningSettings', () {
    test('defaults: off, 9:00 PM, 30 minutes', () {
      const d = PlanningSettings.defaults;
      expect(
        (d.enabled, d.hour, d.minute, d.windowMinutes),
        (false, 21, 0, 30),
      );
      expect(d.time, '21:00');
    });

    test('JSON round trip matches the backend contract', () {
      const p = PlanningSettings(
        enabled: true,
        hour: 9,
        minute: 5,
        windowMinutes: 45,
      );
      expect(p.toJson(), {
        'enabled': true,
        'time': '09:05',
        'windowMinutes': 45,
      });
      expect(PlanningSettings.fromJson(jsonDecode(jsonEncode(p.toJson()))), p);
    });

    test('malformed input falls back per field', () {
      expect(PlanningSettings.fromJson(null), PlanningSettings.defaults);
      expect(PlanningSettings.fromJson('nope'), PlanningSettings.defaults);
      final p = PlanningSettings.fromJson({
        'enabled': true,
        'time': '25:99',
        'windowMinutes': 20,
      });
      expect((p.enabled, p.hour, p.minute, p.windowMinutes), (true, 21, 0, 30));
      expect(PlanningSettings.fromJson({'enabled': 'yes'}).enabled, isFalse);
    });

    test('labels: the window range and the summary', () {
      expect(on.rangeLabel, '9:00 – 9:30 PM');
      expect(on.summary, 'Every day 9:00 – 9:30 PM');
      expect(
        const PlanningSettings(
          hour: 23,
          minute: 45,
          windowMinutes: 30,
        ).rangeLabel,
        '11:45 PM – 12:15 AM',
      );
      expect(
        const PlanningSettings(
          hour: 11,
          minute: 45,
          windowMinutes: 30,
        ).rangeLabel,
        '11:45 AM – 12:15 PM',
      );
      expect(
        const PlanningSettings(
          hour: 8,
          minute: 0,
          windowMinutes: 60,
        ).rangeLabel,
        '8:00 – 9:00 AM',
      );
    });

    test('equality and copyWith', () {
      expect(on.copyWith(windowMinutes: 15), isNot(on));
      expect(on.copyWith(), on);
      expect(on.hashCode, on.copyWith().hashCode);
    });
  });

  group('planPlanningNotifications', () {
    List<PlannedNotification> plan(
      DateTime now, {
      PlanningSettings s = on,
      List<Task> tasks = const [],
      bool bn = false,
      int horizon = 7,
    }) => planPlanningNotifications(
      now: now,
      settings: s,
      tasks: tasks,
      bangla: bn,
      horizonDays: horizon,
    );

    test('disabled: nothing', () {
      expect(
        plan(DateTime(2026, 12, 1, 10), s: on.copyWith(enabled: false)),
        isEmpty,
      );
    });

    test('before today\'s start: a start + last call for today, then every following day (7-day horizon)', () {
      final out = plan(DateTime(2026, 12, 1, 10));
      expect(out.length, 14);
      expect(out.first.at, DateTime(2026, 12, 1, 21, 0));
      expect(out.first.kind, PlanKind.start);
      expect(out[1].at, DateTime(2026, 12, 1, 21, 30));
      expect(out[1].kind, PlanKind.lastCall);
      expect(out.last.at, DateTime(2026, 12, 7, 21, 30));
      expect(out.first.forDay, DateTime(2026, 12, 2), reason: 'about tomorrow');
      expect(out.map((n) => n.at).toList(), [...out.map((n) => n.at)]..sort());
    });

    test('inside today\'s window: only the last call is left for today', () {
      final out = plan(DateTime(2026, 12, 1, 21, 10));
      expect(out.first.kind, PlanKind.lastCall);
      expect(out.first.at, DateTime(2026, 12, 1, 21, 30));
      expect(
        out.length,
        1 + 12,
        reason: 'today: last call only; 6 more days × 2',
      );
    });

    test('after today\'s window: starts again tomorrow', () {
      final out = plan(DateTime(2026, 12, 1, 22, 0));
      expect(out.first.at, DateTime(2026, 12, 2, 21, 0));
      expect(out.length, 12);
    });

    test(
      'skips a day whose next day already has tasks (planned: no nagging)',
      () {
        final out = plan(
          DateTime(2026, 12, 1, 10),
          tasks: [task('a', DateTime(2026, 12, 2, 9))],
        );
        expect(
          out.where((n) => n.at.day == 1),
          isEmpty,
          reason: 'Dec 2 is planned, so nothing on Dec 1',
        );
        expect(out.first.at, DateTime(2026, 12, 2, 21, 0));
        expect(out.length, 12);
      },
    );

    test('a completed task still counts as planned', () {
      final out = plan(
        DateTime(2026, 12, 1, 10),
        tasks: [task('a', DateTime(2026, 12, 2, 9), done: true)],
      );
      expect(out.where((n) => n.at.day == 1), isEmpty);
    });

    test('tasks on other days do not suppress anything', () {
      final out = plan(
        DateTime(2026, 12, 1, 10),
        tasks: [
          task('a', DateTime(2026, 12, 1, 15)),
          task('b', DateTime(2026, 12, 5, 9)),
        ],
      );
      expect(
        out.length,
        14 - 2,
        reason: 'only the day before a task day is skipped (Dec 4 → the 5th)',
      );
      expect(out.where((n) => n.at.day == 4), isEmpty);
    });

    test('custom horizon', () {
      expect(plan(DateTime(2026, 12, 1, 10), horizon: 3).length, 6);
      expect(plan(DateTime(2026, 12, 1, 10), horizon: 1).length, 2);
    });

    test('Bangla phones get Bangla text', () {
      final n = plan(DateTime(2026, 12, 1, 10), bn: true);
      expect(n.first.title, 'আগামীকালের পরিকল্পনা করুন');
      expect(n.first.body, 'আগামীকালের কাজগুলো যোগ করুন — বলুন বা লিখুন।');
      expect(n[1].title, contains('শেষ সুযোগ'));
    });

    test('English wording', () {
      final n = plan(DateTime(2026, 12, 1, 10));
      expect(n.first.title, 'Plan tomorrow');
      expect(n.first.body, "Add tomorrow's tasks — tap to speak or type them.");
      expect(n[1].title, 'Last call to plan tomorrow');
    });

    test('midnight edge: the last call is clamped to 23:59 so it is still about "tomorrow"', () {
      const late = PlanningSettings(
        enabled: true,
        hour: 23,
        minute: 50,
        windowMinutes: 30,
      );
      final out = plan(DateTime(2026, 12, 1, 10), s: late, horizon: 1);
      expect(out.map((n) => n.at).toList(), [
        DateTime(2026, 12, 1, 23, 50),
        DateTime(2026, 12, 1, 23, 59),
      ]);
    });

    test('midnight edge: starting at 23:59 leaves no room for a last call', () {
      const edge = PlanningSettings(
        enabled: true,
        hour: 23,
        minute: 59,
        windowMinutes: 15,
      );
      final out = plan(DateTime(2026, 12, 1, 10), s: edge, horizon: 1);
      expect(out.length, 1);
      expect(out.single.kind, PlanKind.start);
    });

    test('year / month boundary', () {
      final out = plan(DateTime(2026, 12, 31, 10), horizon: 2);
      expect(out.first.forDay, DateTime(2027, 1, 1));
      expect(out[2].at, DateTime(2027, 1, 1, 21, 0));
    });
  });

  group('notification ids', () {
    test('stable per day and kind, unique, inside the reserved range', () {
      final a = planningNotificationId(DateTime(2026, 12, 1), PlanKind.start);
      expect(
        planningNotificationId(DateTime(2026, 12, 1, 15), PlanKind.start),
        a,
        reason: 'time of day is ignored',
      );
      expect(
        planningNotificationId(DateTime(2026, 12, 1), PlanKind.lastCall),
        a + 1,
      );
      final ids = {
        for (var d = 0; d < 400; d++)
          for (final k in PlanKind.values)
            planningNotificationId(DateTime(2026, 1, 1 + d), k),
      };
      expect(ids.length, 800);
      for (final id in ids) {
        expect(id, inInclusiveRange(kPlanningIdBase, kPlanningIdBase + 100000));
        expect(id, lessThan(2147483647));
      }
    });

    test('task alarm ids can never reach the planning range', () {
      for (var i = 0; i < 5000; i++) {
        expect(
          notificationIdFor('task-$i-${i * 7919}'),
          lessThan(kPlanningIdBase),
        );
        expect(
          notificationIdFor('64f1a2b3c4d5e6f7a8b9c0d$i'),
          greaterThanOrEqualTo(0),
        );
      }
    });
  });

  group('showPlanCard', () {
    bool card(DateTime now, {PlanningSettings s = on, int tomorrow = 0}) =>
        showPlanCard(now: now, settings: s, tomorrowCount: tomorrow);

    test('shown from the start time on while tomorrow is empty', () {
      expect(
        card(DateTime(2026, 12, 1, 20, 59)),
        isFalse,
        reason: 'before the start time',
      );
      expect(card(DateTime(2026, 12, 1, 21, 0)), isTrue);
      expect(
        card(DateTime(2026, 12, 1, 21, 20)),
        isTrue,
        reason: 'inside the window',
      );
      expect(
        card(DateTime(2026, 12, 1, 23, 30)),
        isTrue,
        reason: 'later in the evening',
      );
    });

    test('hidden when tomorrow already has tasks or planning is off', () {
      expect(card(DateTime(2026, 12, 1, 22, 0), tomorrow: 1), isFalse);
      expect(
        card(DateTime(2026, 12, 1, 22, 0), s: on.copyWith(enabled: false)),
        isFalse,
      );
    });
  });

  test('isPlanTap: only a plain tap on a planning notification', () {
    expect(isPlanTap(payload: kPlanPayload), isTrue);
    expect(isPlanTap(payload: kPlanPayload, actionId: ''), isTrue);
    expect(isPlanTap(payload: kPlanPayload, actionId: 'snooze:10'), isFalse);
    expect(isPlanTap(payload: '{"id":"t1"}'), isFalse);
    expect(isPlanTap(), isFalse);
  });
}

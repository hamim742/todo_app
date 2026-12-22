import 'dart:async';

import 'package:app/main.dart';
import 'package:app/models/models.dart';
import 'package:app/screens/snooze_sheet.dart';
import 'package:app/services/snooze.dart';
import 'package:app/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_backend.dart';

Task task({
  String id = 't1',
  required DateTime due,
  int remind = 0,
  DateTime? snoozedUntil,
  bool completed = false,
}) => Task(
  id: id,
  title: 'T',
  dueAt: due,
  remindBefore: remind,
  priority: 'medium',
  completed: completed,
  snoozedUntil: snoozedUntil,
);

Future<AppState> started() async {
  final s = AppState();
  await s.start();
  s.stopTicker();
  return s;
}

Future<void> settle(WidgetTester t, [int ms = 1500]) async {
  for (var i = 0; i < ms ~/ 100; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({'notifAsked': true}));

  group('Task.ringAt with snooze', () {
    final now = DateTime(2026, 11, 29, 20, 0);

    test('no snooze: dueAt - remindBefore', () {
      final t = task(due: now.add(const Duration(hours: 1)), remind: 10);
      expect(t.ringAtFor(now), now.add(const Duration(minutes: 50)));
    });

    test('a future snooze wins, even when the deadline already passed', () {
      final until = now.add(const Duration(minutes: 30));
      final t = task(
        due: now.subtract(const Duration(hours: 1)),
        snoozedUntil: until,
      );
      expect(t.ringAtFor(now), until);
      expect(t.isSnoozed(now), isTrue);
      expect(
        t.isMissed,
        isTrue,
        reason: 'snoozing must not hide an overdue task',
      );
    });

    test('a snooze that already passed is ignored', () {
      final t = task(
        due: now.add(const Duration(hours: 2)),
        remind: 30,
        snoozedUntil: now.subtract(const Duration(minutes: 1)),
      );
      expect(t.ringAtFor(now), now.add(const Duration(minutes: 90)));
      expect(t.isSnoozed(now), isFalse);
    });

    test('completed tasks are never "snoozed"', () {
      final t = task(
        due: now,
        snoozedUntil: now.add(const Duration(hours: 1)),
        completed: true,
      );
      expect(t.isSnoozed(now), isFalse);
    });

    test('copyWith sets / clears / keeps the snooze', () {
      final until = now.add(const Duration(minutes: 5));
      final a = task(due: now).copyWith(snoozedUntil: until);
      expect(a.snoozedUntil, until);
      expect(
        a.copyWith(completed: true).snoozedUntil,
        until,
        reason: 'unrelated edits keep it',
      );
      expect(a.copyWith(clearSnooze: true).snoozedUntil, isNull);
    });

    test(
      'fromJson reads snoozedUntil (UTC -> local) and tolerates null/missing',
      () {
        final base = {
          'id': '1',
          'title': 't',
          'dueAt': '2026-11-29T10:00:00.000Z',
          'status': 'pending',
        };
        expect(Task.fromJson(base).snoozedUntil, isNull);
        expect(
          Task.fromJson({...base, 'snoozedUntil': null}).snoozedUntil,
          isNull,
        );
        final t = Task.fromJson({
          ...base,
          'snoozedUntil': '2026-11-29T11:30:00.000Z',
        });
        expect(t.snoozedUntil!.toUtc(), DateTime.utc(2026, 11, 29, 11, 30));
      },
    );
  });

  group('SnoozeMap (local snoozes)', () {
    final now = DateTime(2026, 11, 29, 20, 0);

    test('persists through encode/decode', () {
      final m = SnoozeMap()
        ..set('a', now.add(const Duration(minutes: 10)))
        ..set('b', now.add(const Duration(hours: 1)));
      final back = SnoozeMap.decode(m.encode());
      expect(back.length, 2);
      expect(back.untilFor('a', now), now.add(const Duration(minutes: 10)));
    });

    test('garbage / empty input decodes to an empty map', () {
      expect(SnoozeMap.decode(null).length, 0);
      expect(SnoozeMap.decode('').length, 0);
      expect(SnoozeMap.decode('not json').length, 0);
      expect(SnoozeMap.decode('[1,2]').length, 0);
      expect(
        SnoozeMap.decode('{"a":"x","b":5}').length,
        1,
        reason: 'non-numeric values are dropped',
      );
    });

    test('untilFor only returns future snoozes', () {
      final m = SnoozeMap()
        ..set('past', now.subtract(const Duration(minutes: 1)))
        ..set('future', now.add(const Duration(minutes: 1)));
      expect(m.untilFor('past', now), isNull);
      expect(m.untilFor('future', now), isNotNull);
      expect(m.untilFor('missing', now), isNull);
    });

    test('prune drops entries that already rang and reports how many', () {
      final m = SnoozeMap()
        ..set('old1', now.subtract(const Duration(hours: 1)))
        ..set('old2', now)
        ..set('keep', now.add(const Duration(minutes: 5)));
      expect(m.prune(now), 2);
      expect(m.length, 1);
      expect(m.prune(now), 0);
    });

    test('remove forgets one task', () {
      final m = SnoozeMap()..set('a', now.add(const Duration(minutes: 5)));
      expect(m.remove('a'), isTrue);
      expect(m.remove('a'), isFalse);
    });

    test('applyLocalSnooze: max(local, server) wins; completed untouched', () {
      final local = SnoozeMap()
        ..set('t1', now.add(const Duration(minutes: 30)));
      final due = now.add(const Duration(hours: 3));

      // no server snooze -> local applies
      expect(
        applyLocalSnooze(task(due: due), local, now).snoozedUntil,
        now.add(const Duration(minutes: 30)),
      );
      // server later than local -> server kept
      final later = now.add(const Duration(hours: 1));
      expect(
        applyLocalSnooze(
          task(due: due, snoozedUntil: later),
          local,
          now,
        ).snoozedUntil,
        later,
      );
      // server earlier than local -> local wins
      final earlier = now.add(const Duration(minutes: 5));
      expect(
        applyLocalSnooze(
          task(due: due, snoozedUntil: earlier),
          local,
          now,
        ).snoozedUntil,
        now.add(const Duration(minutes: 30)),
      );
      // completed task stays untouched
      expect(
        applyLocalSnooze(
          task(due: due, completed: true),
          local,
          now,
        ).snoozedUntil,
        isNull,
      );
      // other task id stays untouched
      expect(
        applyLocalSnooze(task(id: 'other', due: due), local, now).snoozedUntil,
        isNull,
      );
    });

    test('a re-sync keeps a local snooze as the alarm time', () {
      final local = SnoozeMap()
        ..set('t1', now.add(const Duration(minutes: 30)));
      final merged = applyLocalSnooze(
        task(due: now.subtract(const Duration(hours: 2))),
        local,
        now,
      );
      expect(merged.ringAtFor(now), now.add(const Duration(minutes: 30)));
    });
  });

  group('notification action parsing', () {
    final payload = snoozePayload(
      taskId: 'abc',
      title: 'Call bank',
      body: "It's time!",
    );

    test('snooze:10 with a payload is understood', () {
      final r = parseSnoozeResponse(
        actionId: snoozeActionId(10),
        payload: payload,
      )!;
      expect(r.taskId, 'abc');
      expect(r.title, 'Call bank');
      expect(r.minutes, 10);
    });

    test('1 hour action', () {
      expect(
        parseSnoozeResponse(
          actionId: snoozeActionId(60),
          payload: payload,
        )!.minutes,
        60,
      );
    });

    test('ignores taps, other actions, bad minutes and broken payloads', () {
      expect(
        parseSnoozeResponse(actionId: null, payload: payload),
        isNull,
      ); // plain tap on the notification
      expect(parseSnoozeResponse(actionId: 'done', payload: payload), isNull);
      expect(
        parseSnoozeResponse(actionId: 'snooze:0', payload: payload),
        isNull,
      );
      expect(
        parseSnoozeResponse(actionId: 'snooze:99999', payload: payload),
        isNull,
      );
      expect(
        parseSnoozeResponse(actionId: 'snooze:x', payload: payload),
        isNull,
      );
      expect(parseSnoozeResponse(actionId: 'snooze:10', payload: null), isNull);
      expect(
        parseSnoozeResponse(actionId: 'snooze:10', payload: 'nope'),
        isNull,
      );
      expect(
        parseSnoozeResponse(actionId: 'snooze:10', payload: '{"title":"x"}'),
        isNull,
      );
    });

    test('labels', () {
      expect(snoozeLabel(10), '10 min');
      expect(snoozeLabel(60), '1 hour');
      expect(snoozeActionId(15), 'snooze:15');
    });

    test('in-app options always include and sort the preferred length', () {
      expect(snoozeOptions(10), [5, 10, 30, 60]);
      expect(snoozeOptions(15), [5, 10, 15, 30, 60]);
    });
  });

  group('snooze length setting', () {
    test('defaults to 10 and survives a restart', () async {
      final a = AppState();
      await a.loadSettings();
      expect(a.snoozeMinutes, 10);
      await a.setSnoozeMinutes(30);
      final b = AppState();
      await b.loadSettings();
      expect(b.snoozeMinutes, 30);
    });

    test('values outside the offered options are ignored', () async {
      final a = AppState();
      await a.loadSettings();
      await a.setSnoozeMinutes(7);
      expect(a.snoozeMinutes, 10);
      SharedPreferences.setMockInitialValues({'snoozeMinutes': 999});
      final b = AppState();
      await b.loadSettings();
      expect(b.snoozeMinutes, 10);
    });
  });

  group('AppState.snooze', () {
    test(
      'optimistic update + per-task busy while in flight, then server value',
      () async {
        final server = FakeServer()..snoozeGate = Completer<void>();
        server.addTask(
          'Overdue',
          due: DateTime.now().subtract(const Duration(hours: 1)),
        );
        await http.runWithClient(() async {
          final s = await started();
          final t = s.tasks.single;
          expect(t.snoozedUntil, isNull);

          final f = s.snooze(t, 10);
          await Future<void>.delayed(const Duration(milliseconds: 50));
          expect(s.busyIds, contains(t.id), reason: 'only this task is busy');
          final during = s.tasks.single.snoozedUntil!;
          expect(
            during.difference(DateTime.now()).inMinutes,
            inInclusiveRange(9, 10),
            reason: 'applied before the server answered',
          );

          server.snoozeGate!.complete();
          expect(await f, isNull);
          expect(s.busyIds, isEmpty);
          expect(s.tasks.single.snoozedUntil, isNotNull);
          // the deadline itself is unchanged, but while the snooze runs the task is not shown as missed
          expect(s.tasks.single.isMissed, isFalse, reason: 'snoozed, not missed');
          expect(server.requests, contains('POST /tasks/${t.id}/snooze'));
          expect(server.bodies['POST /tasks/${t.id}/snooze']!['minutes'], 10);
        }, () => server.client());
      },
    );

    test('rolls back and returns the message when the server fails', () async {
      final server = FakeServer()..failSnooze = true;
      server.addTask(
        'X',
        due: DateTime.now().subtract(const Duration(minutes: 5)),
      );
      await http.runWithClient(() async {
        final s = await started();
        final err = await s.snooze(s.tasks.single, 5);
        expect(err, 'Snooze failed');
        expect(s.tasks.single.snoozedUntil, isNull);
        expect(s.busyIds, isEmpty);
      }, () => server.client());
    });

    test('completed tasks cannot be snoozed (no request sent)', () async {
      final server = FakeServer();
      server.addTask('Done already')['status'] = 'completed';
      await http.runWithClient(() async {
        final s = await started();
        final err = await s.snooze(s.tasks.single, 5);
        expect(err, 'Only pending tasks can be snoozed');
        expect(server.requests.where((r) => r.contains('/snooze')), isEmpty);
      }, () => server.client());
    });

    test('a snooze done from a notification (local prefs) is merged on refresh; past entries are pruned', () async {
      final server = FakeServer();
      final a = server.addTask(
        'Snoozed from the shade',
        due: DateTime.now().subtract(const Duration(hours: 1)),
      );
      final b = server.addTask('Other');
      final until = DateTime.now().add(const Duration(minutes: 20));
      SharedPreferences.setMockInitialValues({
        'notifAsked': true,
        kLocalSnoozesKey:
            (SnoozeMap()
                  ..set(a['id'] as String, until)
                  ..set(
                    b['id'] as String,
                    DateTime.now().subtract(const Duration(minutes: 1)),
                  ))
                .encode(),
      });
      await http.runWithClient(() async {
        final s = await started();
        final ta = s.tasks.firstWhere((t) => t.id == a['id']);
        final tb = s.tasks.firstWhere((t) => t.id == b['id']);
        expect(
          ta.snoozedUntil!.millisecondsSinceEpoch,
          until.millisecondsSinceEpoch,
        );
        expect(ta.ringAt, ta.snoozedUntil);
        expect(tb.snoozedUntil, isNull);
        final prefs = await SharedPreferences.getInstance();
        expect(
          SnoozeMap.decode(prefs.getString(kLocalSnoozesKey)).length,
          1,
          reason: 'the past entry was pruned',
        );
      }, () => server.client());
    });

    test('completing a task forgets its local snooze', () async {
      final server = FakeServer();
      final a = server.addTask(
        'Finish me',
        due: DateTime.now().subtract(const Duration(minutes: 30)),
      );
      SharedPreferences.setMockInitialValues({
        'notifAsked': true,
        kLocalSnoozesKey:
            (SnoozeMap()..set(
                  a['id'] as String,
                  DateTime.now().add(const Duration(minutes: 20)),
                ))
                .encode(),
      });
      await http.runWithClient(() async {
        final s = await started();
        expect(s.tasks.single.snoozedUntil, isNotNull);
        await s.toggleDone(s.tasks.single);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(s.tasks.single.completed, isTrue);
        expect(s.tasks.single.snoozedUntil, isNull);
        final prefs = await SharedPreferences.getInstance();
        await prefs.reload();
        expect(SnoozeMap.decode(prefs.getString(kLocalSnoozesKey)).length, 0);
      }, () => server.client());
    });
  });

  group('canSnooze', () {
    final now = DateTime(2026, 11, 29, 20, 0);
    test(
      'overdue and due-soon tasks yes; completed, future-day and far tasks no',
      () {
        expect(
          canSnooze(task(due: now.subtract(const Duration(hours: 3))), now),
          isTrue,
        );
        expect(
          canSnooze(task(due: now.add(const Duration(hours: 2))), now),
          isTrue,
        );
        expect(
          canSnooze(
            task(due: now.add(const Duration(hours: 2)), completed: true),
            now,
          ),
          isFalse,
        );
        expect(
          canSnooze(task(due: DateTime(2026, 11, 30, 9)), now),
          isFalse,
          reason: 'tomorrow is locked',
        );
        expect(
          canSnooze(task(due: now.add(const Duration(days: 3))), now),
          isFalse,
        );
      },
    );
  });

  testWidgets(
    'overdue task -> Snooze sheet -> pick 10 min -> "Snoozed until" chip',
    (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        appState.stopTicker();
        tester.view.reset();
      });
      final server = FakeServer();
      server.addTask(
        'Pay the rent',
        due: DateTime.now().subtract(const Duration(hours: 1)),
      );

      await http.runWithClient(() async {
        await tester.pumpWidget(const TodoApp());
        appState.start();
        await settle(tester, 2500);
        expect(find.text('Pay the rent'), findsWidgets);
        expect(find.textContaining('Snoozed until'), findsNothing);

        await tester.tap(find.byKey(const ValueKey('snooze-btn-seed0')).first);
        await settle(tester, 700);
        expect(find.text('Snooze reminder'), findsOneWidget);
        expect(find.text('5 min'), findsOneWidget);
        expect(find.text('1 hour'), findsOneWidget);

        await tester.tap(find.text('10 min'));
        await settle(tester, 1500);
        expect(
          find.text('Snooze reminder'),
          findsNothing,
          reason: 'sheet closed',
        );
        expect(find.textContaining('Snoozed until'), findsOneWidget);
        expect(
          find.textContaining('Snoozed · rings at'),
          findsOneWidget,
          reason: 'snackbar',
        );
        expect(server.requests, contains('POST /tasks/seed0/snooze'));
        expect(tester.takeException(), isNull);
      }, () => server.client());
    },
  );
}

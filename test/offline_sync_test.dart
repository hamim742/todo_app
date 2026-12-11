import 'package:app/l10n/lang.dart';
import 'package:app/main.dart';
import 'package:app/models/models.dart';
import 'package:app/services/offline_store.dart';
import 'package:app/state/app_state.dart';
import 'package:app/theme.dart';
import 'package:app/utils/repeat.dart';
import 'package:app/widgets/sync_status.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_backend.dart';

Future<AppState> started() async {
  final s = AppState();
  await s.start();
  s.stopTicker();
  return s;
}

Future<void> inApp(FakeServer server, Future<void> Function() body) =>
    http.runWithClient(body, () => server.client());

/// What is on "disk" for [userId] — reads like a freshly started process would.
Future<OfflineSnapshot?> savedFor(String userId) async {
  final p = await SharedPreferences.getInstance();
  await p.reload();
  return OfflineStore(p).load(userId);
}

DateTime inHours(num h) =>
    DateTime.now().add(Duration(minutes: (h * 60).round()));
List<String> titles(AppState s) => [for (final t in s.tasks) t.title]..sort();
List<String> serverTitles(FakeServer f) =>
    [for (final t in f.tasks) t['title'] as String]..sort();

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({'notifAsked': true}));

  group('repeat arithmetic matches the server', () {
    final now = DateTime.utc(2026, 12, 1, 12);
    test('daily / weekly keep the clock time', () {
      expect(
        nextOccurrence(DateTime.utc(2026, 12, 2, 9), 'daily', now),
        DateTime.utc(2026, 12, 3, 9).toLocal(),
      );
      expect(
        nextOccurrence(DateTime.utc(2026, 12, 2, 9), 'weekly', now),
        DateTime.utc(2026, 12, 9, 9).toLocal(),
      );
    });
    test(
      'monthly clamps to the end of a short month (Jan 31 -> Feb 28 / 29)',
      () {
        expect(
          advanceRepeat(DateTime.utc(2027, 1, 31, 8), 'monthly'),
          DateTime.utc(2027, 2, 28, 8).toLocal(),
        );
        expect(
          advanceRepeat(DateTime.utc(2028, 1, 31, 8), 'monthly'),
          DateTime.utc(2028, 2, 29, 8).toLocal(),
        );
        expect(
          advanceRepeat(DateTime.utc(2026, 12, 15, 8), 'monthly'),
          DateTime.utc(2027, 1, 15, 8).toLocal(),
        );
      },
    );
    test('occurrences already in the past are skipped', () {
      expect(
        nextOccurrence(DateTime.utc(2026, 11, 1, 9), 'daily', now),
        DateTime.utc(2026, 12, 2, 9).toLocal(),
      );
    });
  });

  group('cache serialisation', () {
    test('Task and Goal round-trip through the server JSON shape', () {
      final t = Task(
        id: 'a',
        title: 'x',
        dueAt: DateTime(2026, 12, 3, 9),
        remindBefore: 5,
        priority: 'high',
        completed: true,
        repeat: 'weekly',
        goalId: 'g',
        description: 'd',
        completedAt: DateTime(2026, 12, 2),
        snoozedUntil: DateTime(2026, 12, 3, 8),
      );
      final back = Task.fromJson(t.toJson());
      expect(back.toJson(), t.toJson());
      final g = Goal(
        id: 'g',
        title: 'G',
        targetDate: DateTime(2027, 1, 1),
        total: 4,
        completed: 1,
        missed: 1,
        pending: 2,
        progress: 25,
      );
      expect(Goal.fromJson(g.toJson()).toJson(), g.toJson());
    });

    test('goal numbers are re-counted from tasks', () {
      final now = DateTime(2026, 12, 1, 12);
      Task t(String id, bool done, DateTime due, [String? goal = 'g']) => Task(
        id: id,
        title: id,
        dueAt: due,
        remindBefore: 0,
        priority: 'low',
        completed: done,
        goalId: goal,
      );
      final g =
          Goal(
            id: 'g',
            title: 'G',
            total: 0,
            completed: 0,
            missed: 0,
            pending: 0,
            progress: 0,
          ).withStatsFrom([
            t('1', true, now.subtract(const Duration(days: 1))),
            t('2', false, now.subtract(const Duration(hours: 1))),
            t('3', false, now.add(const Duration(hours: 1))),
            t('4', false, now.add(const Duration(hours: 1)), null),
          ], now);
      expect(
        [g.total, g.completed, g.missed, g.pending, g.progress],
        [3, 1, 1, 1, 33],
      );
    });
  });

  group('offline-first', () {
    test('create, edit, complete and delete offline, then everything reaches the server', () async {
      final server = FakeServer()
        ..addTask('Edit me', due: inHours(3))
        ..addTask('Finish me', due: inHours(-1))
        ..addTask('Delete me', due: inHours(4));
      await inApp(server, () async {
        final s = await started();
        expect(titles(s), ['Delete me', 'Edit me', 'Finish me']);

        server.offline = true;
        expect(
          await s.addTask(title: 'Brand new', dueAt: inHours(5)),
          isNull,
          reason: 'queued, not an error',
        );
        expect(s.offline, isTrue);
        final edit = s.tasks.firstWhere((t) => t.title == 'Edit me');
        expect(
          await s.updateTask(
            edit,
            title: 'Edited',
            dueAt: edit.dueAt,
            remindBefore: 10,
            priority: 'high',
            repeat: 'none',
          ),
          isNull,
        );
        expect(
          await s.toggleDone(s.tasks.firstWhere((t) => t.title == 'Finish me')),
          isNull,
        );
        final del = s.tasks.firstWhere((t) => t.title == 'Delete me');
        s.deleteWithUndo(del);

        // everything is visible at once, offline
        expect(titles(s), ['Brand new', 'Edited', 'Finish me']);
        expect(
          s.tasks.firstWhere((t) => t.title == 'Finish me').completed,
          isTrue,
        );
        expect(
          s.pendingChanges,
          3,
          reason: 'create + edit + complete queued; the delete is still in its undo window',
        );

        await Future<void>.delayed(
          AppState.undoWindow + const Duration(milliseconds: 300),
        );
        expect(s.pendingChanges, 4);
        expect(serverTitles(server), [
          'Delete me',
          'Edit me',
          'Finish me',
        ], reason: 'nothing reached the server yet');

        server.offline = false;
        await s.syncNow();
        await Future<void>.delayed(
          const Duration(milliseconds: 200),
        ); // the follow-up refresh

        expect(s.pendingChanges, 0);
        expect(s.offline, isFalse);
        expect(serverTitles(server), ['Brand new', 'Edited', 'Finish me']);
        expect(
          server.tasks.firstWhere((t) => t['title'] == 'Finish me')['status'],
          'completed',
        );
        expect(
          server.tasks.firstWhere((t) => t['title'] == 'Edited')['priority'],
          'high',
        );
        expect(
          s.tasks.every((t) => !isLocalId(t.id)),
          isTrue,
          reason: 'server ids everywhere after the sync',
        );
        expect(titles(s), ['Brand new', 'Edited', 'Finish me']);
      });
    });

    test('a goal created offline and a task that references it: ids are mapped in order', () async {
      final server = FakeServer();
      await inApp(server, () async {
        final s = await started();
        server.offline = true;
        await s.addGoal('Learn English', null);
        final goal = s.goals.single;
        expect(isLocalId(goal.id), isTrue);
        await s.addTask(title: 'Lesson 1', dueAt: inHours(2), goalId: goal.id);
        expect(
          s.goals.single.total,
          1,
          reason: 'goal numbers are counted on the phone',
        );
        expect(s.pendingChanges, 2);

        server.offline = false;
        await s.syncNow();
        await Future<void>.delayed(const Duration(milliseconds: 200));

        expect(s.pendingChanges, 0);
        final serverGoal = server.goals.single;
        expect(
          server.tasks.single['goalId'],
          serverGoal['id'],
          reason: 'the task was sent with the goal\'s real id',
        );
        expect(isLocalId(server.tasks.single['goalId'] as String), isFalse);
        expect(s.goals.single.id, serverGoal['id']);
        expect(s.tasks.single.goalId, serverGoal['id']);
      });
    });

    test('a goal created and deleted offline leaves nothing on the server and its task ends up without a goal', () async {
      final server = FakeServer();
      await inApp(server, () async {
        final s = await started();
        server.offline = true;
        await s.addGoal('Temp', null);
        await s.addTask(
          title: 'Keep',
          dueAt: inHours(2),
          goalId: s.goals.single.id,
        );
        await s.deleteGoal(s.goals.single);
        expect(s.goals, isEmpty);
        expect(s.tasks.single.goalId, isNull);

        server.offline = false;
        await s.syncNow();
        expect(server.goals, isEmpty);
        expect(server.tasks.single['title'], 'Keep');
        expect(server.tasks.single['goalId'], isNull);
      });
    });

    test('goals can be renamed and deleted offline', () async {
      final server = FakeServer()
        ..addGoal('Old name')
        ..addGoal('Remove me');
      await inApp(server, () async {
        final s = await started();
        server.offline = true;
        await s.updateGoal(
          s.goals.firstWhere((g) => g.title == 'Old name'),
          title: 'New name',
        );
        await s.deleteGoal(s.goals.firstWhere((g) => g.title == 'Remove me'));
        expect([for (final g in s.goals) g.title], ['New name']);
        server.offline = false;
        await s.syncNow();
        expect([for (final g in server.goals) g['title']], ['New name']);
      });
    });

    test('one refused change is dropped with a message and does not block the ones behind it', () async {
      final server = FakeServer()..addTask('Gone elsewhere', due: inHours(-1));
      await inApp(server, () async {
        final s = await started();
        server.offline = true;
        await s.toggleDone(
          s.tasks.single,
        ); // will 404: deleted on another device meanwhile
        await s.addTask(
          title: '   ',
          dueAt: inHours(1),
        ); // the server refuses a blank title
        await s.addTask(title: 'Good one', dueAt: inHours(2));
        expect(s.pendingChanges, 3);

        server.tasks.removeWhere((t) => t['title'] == 'Gone elsewhere');
        server.offline = false;
        await s.syncNow();
        await Future<void>.delayed(const Duration(milliseconds: 200));

        expect(s.pendingChanges, 0, reason: 'the queue is not stuck');
        expect(serverTitles(server), ['Good one']);
        expect(
          titles(s),
          ['Good one'],
          reason: 'the refused task and the vanished one are gone from the phone too',
        );
        expect(s.syncNotice.value, isNotNull, reason: 'the user is told, once');
      });
    });

    test('an online change the server refuses comes back as the error message and is rolled back', () async {
      final server = FakeServer();
      await inApp(server, () async {
        final s = await started();
        final err = await s.addTask(title: '  ', dueAt: inHours(1));
        expect(err, 'Title is required');
        expect(s.tasks, isEmpty);
        expect(s.pendingChanges, 0);
      });
    });

    test(
      'a server outage (5xx) keeps the changes queued and retries later',
      () async {
        final server = FakeServer()..addTask('A', due: inHours(-1));
        await inApp(server, () async {
          final s = await started();
          server.serverDown = true;
          expect(await s.toggleDone(s.tasks.single), isNull);
          expect(s.pendingChanges, 1);
          expect(
            s.tasks.single.completed,
            isTrue,
            reason: 'still shown as done',
          );
          server.serverDown = false;
          await s.syncNow();
          expect(s.pendingChanges, 0);
          expect(server.tasks.single['status'], 'completed');
        });
      },
    );

    test('lost response: a create that reached the server is not created a second time', () async {
      final server = FakeServer()..loseResponse.add('POST /tasks');
      await inApp(server, () async {
        final s = await started();
        expect(await s.addTask(title: 'Only once', dueAt: inHours(2)), isNull);
        expect(server.tasks, hasLength(1), reason: 'the server did create it');
        expect(s.pendingChanges, 1, reason: 'but the phone never heard back');

        await s.syncNow();
        await Future<void>.delayed(const Duration(milliseconds: 200));
        expect(server.tasks, hasLength(1), reason: 'no duplicate');
        expect(server.requests.where((r) => r == 'POST /tasks'), hasLength(1));
        expect(s.pendingChanges, 0);
        expect(s.tasks.single.id, server.tasks.single['id']);
      });
    });

    test('lost response for a goal create is resolved the same way', () async {
      final server = FakeServer()..loseResponse.add('POST /goals');
      await inApp(server, () async {
        final s = await started();
        await s.addGoal('Once', null);
        expect(server.goals, hasLength(1));
        await s.syncNow();
        expect(server.goals, hasLength(1));
        expect(s.goals.single.id, server.goals.single['id']);
      });
    });

    test('completing a repeating task offline creates the next one locally, without duplicates after the sync', () async {
      final server = FakeServer();
      final seeded = server.addTask('Medicine', due: inHours(-0.5));
      seeded['repeat'] = 'daily';
      await inApp(server, () async {
        final s = await started();
        server.offline = true;
        await s.toggleDone(s.tasks.single);

        expect(s.tasks, hasLength(2));
        final next = s.tasks.firstWhere((t) => !t.completed);
        expect(isLocalId(next.id), isTrue);
        expect(next.repeat, 'daily');
        expect(
          next.dueAt,
          nextOccurrence(
            DateTime.parse(seeded['dueAt'] as String),
            'daily',
            DateTime.now(),
          ),
        );
        expect(
          s.pendingChanges,
          1,
          reason: 'only the completion is sent; the next one is the server\'s to create',
        );

        server.offline = false;
        await s.syncNow();
        await Future<void>.delayed(const Duration(milliseconds: 200));
        expect(s.tasks, hasLength(2));
        expect(s.tasks.where((t) => !t.completed), hasLength(1));
        expect(s.tasks.every((t) => !isLocalId(t.id)), isTrue);
        expect(server.tasks, hasLength(2));
        expect(
          s.tasks
              .firstWhere((t) => !t.completed)
              .dueAt
              .difference(next.dueAt)
              .abs(),
          lessThan(const Duration(seconds: 1)),
          reason: 'same time as the local guess',
        );
      });
    });

    test(
      'a task can be ticked off ahead of its day, offline too (queued)',
      () async {
        final server = FakeServer()
          ..addTask('Later', due: DateTime.now().add(const Duration(days: 3)));
        await inApp(server, () async {
          final s = await started();
          server.offline = true;
          final err = await s.toggleDone(s.tasks.single);
          expect(err, isNull);
          expect(s.tasks.single.completed, isTrue);
          expect(s.pendingChanges, 1);
          server.offline = false;
          await s.syncNow();
          expect(server.tasks.single['status'], 'completed');
        });
      },
    );

    test('snooze offline: queued, deadline untouched, sent as the time that is left', () async {
      final server = FakeServer()..addTask('Call', due: inHours(-0.1));
      await inApp(server, () async {
        final s = await started();
        final due = s.tasks.single.dueAt;
        server.offline = true;
        expect(await s.snooze(s.tasks.single, 30), isNull);
        expect(s.tasks.single.snoozedUntil, isNotNull);
        expect(s.tasks.single.dueAt, due);
        server.offline = false;
        await s.syncNow();
        final minutes =
            server.bodies['POST /tasks/${server.tasks.single['id']}/snooze']!['minutes']
                as int;
        expect(minutes, inInclusiveRange(29, 30));
        expect(s.pendingChanges, 0);
      });
    });

    test('editing a task created offline: the edit follows the create and arrives with the real id', () async {
      final server = FakeServer();
      await inApp(server, () async {
        final s = await started();
        server.offline = true;
        await s.addTask(title: 'Draft', dueAt: inHours(2));
        await s.updateTask(
          s.tasks.single,
          title: 'Final',
          dueAt: inHours(3),
          remindBefore: 15,
          priority: 'high',
          repeat: 'none',
        );
        expect(s.tasks.single.title, 'Final');
        server.offline = false;
        await s.syncNow();
        await Future<void>.delayed(const Duration(milliseconds: 200));
        expect(server.tasks, hasLength(1));
        expect(server.tasks.single['title'], 'Final');
        expect(server.tasks.single['priority'], 'high');
        expect(s.pendingChanges, 0);
      });
    });

    test(
      'deleting a task created offline leaves nothing on the server',
      () async {
        final server = FakeServer();
        await inApp(server, () async {
          final s = await started();
          server.offline = true;
          await s.addTask(title: 'Oops', dueAt: inHours(2));
          s.deleteWithUndo(s.tasks.single);
          await Future<void>.delayed(
            AppState.undoWindow + const Duration(milliseconds: 300),
          );
          server.offline = false;
          await s.syncNow();
          // the create had been attempted while offline (so it might have reached the server): it is resolved, then
          // the delete follows — either way the server ends up without the task
          expect(server.tasks, isEmpty);
          expect(s.tasks, isEmpty);
          expect(s.pendingChanges, 0);
        });
      },
    );
  });

  group('persistence & isolation', () {
    test('restart: cache shown instantly while offline, changes survive and sync later', () async {
      final server = FakeServer()..addTask('Seeded', due: inHours(-1));
      await inApp(server, () async {
        final s = await started();
        server.offline = true;
        await s.addTask(title: 'Made offline', dueAt: inHours(3));
        await s.toggleDone(s.tasks.firstWhere((t) => t.title == 'Seeded'));
        expect(s.pendingChanges, 2);

        // "kill the app" and start it again with the phone still offline
        await (await SharedPreferences.getInstance())
            .reload(); // a new process reads the disk
        final s2 = AppState();
        await s2.start();
        s2.stopTicker();
        expect(s2.status, StartStatus.ready);
        expect(s2.firstLoadDone, isTrue);
        expect(
          s2.error,
          isNull,
          reason: 'offline with saved data is not an error',
        );
        expect(titles(s2), ['Made offline', 'Seeded']);
        expect(
          s2.tasks.firstWhere((t) => t.title == 'Seeded').completed,
          isTrue,
        );
        expect(s2.pendingChanges, 2);
        expect(s2.offline, isTrue);

        server.offline = false;
        await s2.syncNow();
        await Future<void>.delayed(const Duration(milliseconds: 200));
        expect(s2.pendingChanges, 0);
        expect(serverTitles(server), ['Made offline', 'Seeded']);
        expect(
          server.tasks.firstWhere((t) => t['title'] == 'Seeded')['status'],
          'completed',
        );
      });
    });

    test('a changed id after the sync is also what is saved', () async {
      final server = FakeServer();
      await inApp(server, () async {
        final s = await started();
        server.offline = true;
        await s.addTask(title: 'T', dueAt: inHours(3));
        server.offline = false;
        await s.syncNow();
        await Future<void>.delayed(const Duration(milliseconds: 200));
        final snap = (await savedFor(s.user!.id))!;
        expect(snap.outbox, isEmpty);
        expect(snap.tasks.single['id'], server.tasks.single['id']);
      });
    });

    test('each account has its own cache: another account never sees or sends someone else\'s changes', () async {
      final server = FakeServer();
      await inApp(server, () async {
        final s = await started();
        final guestId = s.user!.id;
        server.offline = true;
        await s.addTask(title: 'Guest secret', dueAt: inHours(2));
        expect(s.pendingChanges, 1);
        server.offline = false;

        // sign in to a real account (without bringing the guest's tasks)
        final out = await s.signIn(
          email: FakeServer.accountEmail,
          password: 'secret12',
        );
        expect(out.ok, isTrue);
        expect(s.user!.id, isNot(guestId));
        expect(titles(s), isNot(contains('Guest secret')));
        expect(
          s.pendingChanges,
          0,
          reason: 'the guest\'s queue is not the account\'s',
        );
        await s.syncNow();
        expect(
          serverTitles(server),
          isNot(contains('Guest secret')),
          reason: 'never sent as the account',
        );
        expect(
          server.requests.where((r) => r == 'POST /tasks'),
          isEmpty,
          reason: 'the guest\'s change was never posted as the account',
        );

        // the guest's saved copy is kept (it still has an unsent change); the account's is separate
        expect((await savedFor(guestId))?.outbox, hasLength(1));
        expect((await savedFor(s.user!.id))?.outbox ?? [], isEmpty);
      });
    });

    test(
      'sign-out removes the saved copy of the account from the phone',
      () async {
        final server = FakeServer()..addTask('Mine', due: inHours(2));
        await inApp(server, () async {
          final s = await started();
          await s.signIn(email: FakeServer.accountEmail, password: 'secret12');
          final id = s.user!.id;
          await Future<void>.delayed(
            const Duration(milliseconds: 50),
          ); // the save runs in the background
          expect(await savedFor(id), isNotNull);
          await s.signOut();
          expect(
            await savedFor(id),
            isNull,
            reason: 'no leftover tasks of the signed-out account',
          );
          expect(s.tasks, isEmpty);
        });
      },
    );

    test('unsent guest changes are sent before the guest\'s tasks are merged into an account', () async {
      final server = FakeServer();
      await inApp(server, () async {
        final s = await started();
        server.offline = true;
        await s.addTask(title: 'Offline guest task', dueAt: inHours(2));
        server.offline = false;
        final out = await s.signIn(
          email: FakeServer.accountEmail,
          password: 'secret12',
          bringTasks: true,
        );
        expect(out.ok, isTrue);
        expect(
          serverTitles(server),
          contains('Offline guest task'),
          reason: 'it reached the server first, so the merge carries it',
        );
        expect(out.merged, greaterThanOrEqualTo(1));
      });
    });
  });

  group('UI cue', () {
    tearDown(() => appState.resetForTest());

    Widget host() => MaterialApp(
      key: UniqueKey(),
      theme: buildTheme(Brightness.light),
      home: const Scaffold(body: SyncStatusBar()),
    );

    setUp(() => appLang.value = AppLang.en);

    testWidgets(
      'nothing when everything is saved; offline / syncing / waiting otherwise',
      (tester) async {
        await tester.pumpWidget(host());
        expect(find.byKey(const ValueKey('sync-status')), findsNothing);

        appState.offline = true;
        await tester.pumpWidget(host());
        expect(find.text('Offline — changes will sync'), findsOneWidget);
      },
    );
  });

  group('first start with no connection', () {
    test('the app opens and works on the phone; the first connection sends everything', () async {
      final server = FakeServer()..offline = true;
      await inApp(server, () async {
        final s = await started();
        expect(s.status, StartStatus.ready, reason: 'no retry screen');
        expect(s.isLocalOnly, isTrue);
        expect(s.isGuest, isTrue);
        expect(
          await s.addTask(title: 'Pay electricity bill', dueAt: inHours(5)),
          isNull,
        );
        expect(titles(s), ['Pay electricity bill']);
        expect(server.tasks, isEmpty);

        server.offline = false;
        await s.refresh(silent: true);
        await s.flushOutbox();
        expect(s.isLocalOnly, isFalse, reason: 'joined as a real guest');
        expect(serverTitles(server), ['Pay electricity bill']);
        expect(titles(s), ['Pay electricity bill']);
      });
    });

    test(
      'still offline on the next start: the saved tasks are there again',
      () async {
        final server = FakeServer()..offline = true;
        await inApp(server, () async {
          final s = await started();
          await s.addTask(title: 'Buy medicine', dueAt: inHours(2));
          await Future<void>.delayed(
            const Duration(milliseconds: 20),
          ); // let the save land
          final again = await started();
          expect(again.isLocalOnly, isTrue);
          expect(titles(again), ['Buy medicine']);
        });
      },
    );
  });
}

// The fixes from the end-to-end "real user" review: typed sentences take effect on Save, tasks can be ticked off
// ahead of their day, delete is in the edit form, missed tasks move in one tap, and the Ibadat tab.
import 'package:app/main.dart';
import 'package:app/utils/dates.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_backend.dart';

Future<void> settle(WidgetTester t, [int ms = 1500]) async {
  for (var i = 0; i < ms ~/ 100; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  Future<FakeServer> boot(
    WidgetTester tester, {
    Size size = const Size(412, 1400),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      appState.stopTicker();
      tester.view.reset();
    });
    SharedPreferences.setMockInitialValues({'notifAsked': true});
    await appState.loadSettings();
    await appState.setPrayerTimesEnabled(
      true,
    ); // the prefs instance outlives a test
    return FakeServer();
  }

  Future<void> start(WidgetTester tester) async {
    await tester.pumpWidget(const TodoApp());
    appState.start();
    await settle(tester, 2500);
  }

  DateTime tomorrowAt(int h) {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day + 1, h);
  }

  group('typing a whole sentence and pressing Save', () {
    testWidgets(
      'the date and time it says are used, without tapping "Fill from text"',
      (tester) async {
        final server = await boot(tester);
        await http.runWithClient(() async {
          await start(tester);
          await tester.tap(find.text('New task'));
          await settle(tester, 800);
          await tester.enterText(
            find.byType(TextField).first,
            'Call mom tomorrow at 5 pm',
          );
          await tester.pump(
            const Duration(milliseconds: 50),
          ); // well before the suggestion chip appears
          await tester.ensureVisible(find.text('Save task'));
          await tester.tap(find.text('Save task'));
          await settle(tester, 1500);
          final saved = server.tasks.single;
          expect(saved['title'], 'Call mom');
          expect(
            DateTime.parse(saved['dueAt'] as String).toLocal(),
            tomorrowAt(17),
          );
        }, () => server.client());
      },
    );

    testWidgets('a day and time picked by hand are kept', (tester) async {
      final server = await boot(tester);
      await http.runWithClient(() async {
        await start(tester);
        await tester.tap(find.text('New task'));
        await settle(tester, 800);
        await tester.enterText(
          find.byType(TextField).first,
          'Pay bill tomorrow at 5 pm',
        );
        await tester.tap(find.text('Next week').last);
        await settle(tester, 300);
        await tester.ensureVisible(find.text('Save task'));
        await tester.tap(find.text('Save task'));
        await settle(tester, 1500);
        final due = DateTime.parse(server.tasks.single['dueAt'] as String)
            .toLocal();
        final n = DateTime.now();
        expect(
          DateTime(due.year, due.month, due.day),
          DateTime(n.year, n.month, n.day + 7),
        );
      }, () => server.client());
    });
  });

  testWidgets('a task can be ticked off ahead of its day', (tester) async {
    final server = await boot(tester);
    final t = server.addTask('Electricity bill', due: tomorrowAt(10));
    await http.runWithClient(() async {
      await start(tester);
      await tester.tap(find.byTooltip('Mark as done').first);
      await settle(tester, 1200);
      expect(
        server.tasks.singleWhere((x) => x['id'] == t['id'])['status'],
        'completed',
      );
      expect(tester.takeException(), isNull);
    }, () => server.client());
  });

  testWidgets('delete from the edit form, with Undo', (tester) async {
    final server = await boot(tester);
    server.addTask('Old reminder', due: tomorrowAt(9));
    await http.runWithClient(() async {
      await start(tester);
      await tester.tap(find.text('Old reminder'));
      await settle(tester, 800);
      await tester.ensureVisible(find.byKey(const ValueKey('task-delete')));
      await tester.tap(find.byKey(const ValueKey('task-delete')));
      await settle(tester, 600);
      expect(find.text('Old reminder'), findsNothing);
      expect(find.text('Undo'), findsOneWidget);
      await settle(tester, 4500); // the undo window passes → really deleted
      expect(server.tasks, isEmpty);
    }, () => server.client());
  });

  group('a missed task, moved in one tap', () {
    test('"Later today" stays today, or is not offered', () {
      final noon = DateTime(2026, 12, 23, 12, 10);
      expect(laterTodaySlot(noon), DateTime(2026, 12, 23, 13, 30));
      expect(canRescheduleLaterToday(noon), isTrue);
      expect(canRescheduleLaterToday(DateTime(2026, 12, 23, 22, 29)), isTrue);
      expect(canRescheduleLaterToday(DateTime(2026, 12, 23, 22, 57)), isFalse);
    });

    testWidgets('"Tomorrow": same time tomorrow', (tester) async {
      final server = await boot(tester);
      final n = DateTime.now();
      final t = server.addTask(
        'Call the bank',
        due: DateTime(n.year, n.month, n.day - 1, 11, 30),
      );
      await http.runWithClient(() async {
        await start(tester);
        await tester.tap(
          find.byKey(ValueKey('reschedule-tomorrow-${t['id']}')),
        );
        await settle(tester, 1200);
        final due = DateTime.parse(server.tasks.single['dueAt'] as String)
            .toLocal();
        expect(due, DateTime(n.year, n.month, n.day + 1, 11, 30));
        expect(
          find.byKey(ValueKey('reschedule-tomorrow-${t['id']}')),
          findsNothing,
        ); // no longer missed
      }, () => server.client());
    });

    testWidgets('"Later today": about an hour from now, on the half hour', (
      tester,
    ) async {
      final server = await boot(tester);
      final n = DateTime.now();
      final t = server.addTask(
        'Send the file',
        due: n.subtract(const Duration(hours: 3)),
      );
      await http.runWithClient(() async {
        await start(tester);
        if (!canRescheduleLaterToday(DateTime.now())) {
          // after ~22:30 the slot is tomorrow: only "কাল" is offered
          expect(
            find.byKey(ValueKey('reschedule-later-${t['id']}')),
            findsNothing,
          );
          return;
        }
        await tester.tap(find.byKey(ValueKey('reschedule-later-${t['id']}')));
        await settle(tester, 1200);
        final due = DateTime.parse(server.tasks.single['dueAt'] as String)
            .toLocal();
        expect(due.minute % 30, 0);
        expect(
          due.difference(DateTime.now()).inMinutes,
          inInclusiveRange(55, 95),
        );
      }, () => server.client());
    });

    testWidgets(
      'a repeating missed task has no such buttons (its next date exists)',
      (tester) async {
        final server = await boot(tester);
        final n = DateTime.now();
        final t = server.addTask(
          'Medicine',
          due: DateTime(n.year, n.month, n.day - 1, 9),
        );
        t['repeat'] = 'daily';
        await http.runWithClient(() async {
          await start(tester);
          expect(
            find.byKey(ValueKey('reschedule-tomorrow-${t['id']}')),
            findsNothing,
          );
        }, () => server.client());
      },
    );
  });

  group('the Ibadat tab', () {
    testWidgets(
      'is always in the bar, opens the hub, its prayer card opens Prayer times; turning prayer reminders off keeps it',
      (tester) async {
        final server = await boot(tester);
        await http.runWithClient(() async {
          await start(tester);
          expect(find.byKey(const ValueKey('tab-ibadat')), findsOneWidget);
          await tester.tap(find.text('Ibadat').last);
          await settle(tester, 1000);
          expect(
            find.byKey(const ValueKey('ibadat-prayer-card')),
            findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey('ibadat-tile-kalima')),
            findsOneWidget,
          );
          expect(
            find.text('New task'),
            findsNothing,
          ); // no task buttons on this tab

          // the prayer card leads to the prayer times page (and to Ramadan from there as before)
          await tester.tap(find.byKey(const ValueKey('ibadat-prayer-card')));
          await settle(tester, 1200);
          expect(find.byKey(const ValueKey('next-prayer')), findsOneWidget);
          expect(find.byKey(const ValueKey('prayer-asr')), findsOneWidget);

          // switching the prayer reminders off no longer hides the tab
          await tester.dragUntilVisible(
            find.byKey(const ValueKey('prayer-toggle')),
            find.byType(Scrollable).first,
            const Offset(0, -300),
          );
          await tester.ensureVisible(
            find.byKey(const ValueKey('prayer-toggle')),
          );
          await settle(tester, 300);
          await tester.tap(find.byKey(const ValueKey('prayer-toggle')));
          await settle(tester, 800);
          expect(appState.prayerTimesEnabled, isFalse);
          await tester.binding.handlePopRoute(); // system back
          await settle(tester, 800);
          expect(find.byKey(const ValueKey('tab-ibadat')), findsOneWidget);
          expect(
            find.byKey(const ValueKey('ibadat-prayer-card')),
            findsOneWidget,
          );
          await appState.setPrayerTimesEnabled(true);
          expect(tester.takeException(), isNull);
        }, () => server.client());
      },
    );
  });
}

import 'package:app/main.dart';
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
  testWidgets('Completed page: hero numbers, filters, grouping, reopen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      appState.stopTicker();
      tester.view.reset();
    });
    SharedPreferences.setMockInitialValues({'notifAsked': true});

    final now = DateTime.now();
    DateTime day(int off, int h, int m) =>
        DateTime(now.year, now.month, now.day + off, h, m);
    final server = FakeServer();
    void done(String title, {required DateTime due, required DateTime at}) {
      final t = server.addTask(title, due: due);
      t['status'] = 'completed';
      t['completedAt'] = at.toUtc().toIso8601String();
    }

    // today 00:01 is never in the future: one on time, one 2 h late; one yesterday; one 3 days ago
    done('On time today', due: day(0, 12, 0), at: day(0, 0, 1));
    done('Late today', due: day(-1, 22, 1), at: day(0, 0, 1));
    done('Yesterday job', due: day(-1, 12, 0), at: day(-1, 9, 0));
    done('Old job', due: day(-3, 12, 0), at: day(-3, 9, 0));
    server.addTask('Still pending', due: day(0, 23, 59));

    await http.runWithClient(() async {
      await tester.pumpWidget(const TodoApp());
      appState.start();
      await settle(tester, 2500);

      await tester.tap(find.byKey(const ValueKey('open-completed')));
      await settle(tester, 2000);
      expect(tester.takeException(), isNull);

      // hero
      expect(find.textContaining('4'), findsWidgets);
      expect(find.textContaining('tasks completed'), findsOneWidget);
      expect(find.text('2 today · 4 this week'), findsOneWidget);
      expect(find.text('75%'), findsOneWidget); // 3 of 4 on time
      expect(find.text('on time'), findsWidgets);

      // grouping labels
      expect(find.text('Today'), findsWidgets);
      expect(find.text('Yesterday'), findsOneWidget);
      // the same hint as the website sits under the list
      await tester.dragUntilVisible(
        find.text('Tap the check to move a task back to pending.'),
        find.byType(ListView).first,
        const Offset(0, -300),
      );
      expect(
        find.text('Tap the check to move a task back to pending.'),
        findsOneWidget,
      );
      expect(find.text('Late today'), findsOneWidget);
      expect(find.text('Late by 2 h'), findsOneWidget);
      expect(find.text('Still pending'), findsNothing);

      // filter: Late
      await tester.ensureVisible(find.byKey(const ValueKey('filter-late')));
      await tester.tap(find.byKey(const ValueKey('filter-late')));
      await settle(tester, 800);
      expect(find.text('Late today'), findsOneWidget);
      expect(find.text('Yesterday job'), findsNothing);
      expect(tester.takeException(), isNull);

      // filter: On time
      await tester.ensureVisible(find.byKey(const ValueKey('filter-onTime')));
      await tester.tap(find.byKey(const ValueKey('filter-onTime')));
      await settle(tester, 800);
      expect(find.text('Late today'), findsNothing);
      expect(find.text('Yesterday job'), findsOneWidget);

      // back to all
      await tester.ensureVisible(find.byKey(const ValueKey('filter-all')));
      await tester.tap(find.byKey(const ValueKey('filter-all')));
      await settle(tester, 800);
      expect(find.text('Old job'), findsOneWidget);

      // reopen from the check button: it leaves the page and the count drops
      await tester.tap(
        find.byIcon(Icons.check_circle_rounded).first,
        warnIfMissed: false,
      );
      await settle(tester, 1500);
      expect(find.textContaining('3'), findsWidgets);
      expect(find.text('2 today · 4 this week'), findsNothing);
      expect(tester.takeException(), isNull);
    }, () => server.client());
  });

  testWidgets('Completed page: empty state and empty-for-filter state', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      appState.stopTicker();
      tester.view.reset();
    });
    SharedPreferences.setMockInitialValues({'notifAsked': true});
    final server = FakeServer()..addTask('Only pending');

    await http.runWithClient(() async {
      await tester.pumpWidget(const TodoApp());
      appState.start();
      await settle(tester, 2500);
      await tester.tap(find.byKey(const ValueKey('open-completed')));
      await settle(tester, 1500);
      expect(find.text('No completed tasks yet'), findsOneWidget);
      expect(find.byIcon(Icons.emoji_events_rounded), findsOneWidget);
      expect(tester.takeException(), isNull);

      // complete the task (due in 2 h; make sure it is today) then use a filter that matches nothing
      final t = server.tasks.first;
      t['status'] = 'completed';
      t['dueAt'] = DateTime.now()
          .add(const Duration(minutes: 30))
          .toUtc()
          .toIso8601String();
      t['completedAt'] = DateTime.now().toUtc().toIso8601String();
      await appState.refresh(silent: true);
      await settle(tester, 1500);
      expect(find.text('1  task completed'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const ValueKey('filter-late')));
      await tester.tap(find.byKey(const ValueKey('filter-late')));
      await settle(tester, 800);
      expect(find.text('Nothing here for this filter'), findsOneWidget);
      await tester.tap(find.text('Show all'));
      await settle(tester, 800);
      expect(find.text('Only pending'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }, () => server.client());
  });
}

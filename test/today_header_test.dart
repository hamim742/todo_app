import 'package:app/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_backend.dart';

Future<void> settle(WidgetTester t, [int ms = 2000]) async {
  for (var i = 0; i < ms ~/ 100; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  for (final width in [412.0, 320.0]) {
    testWidgets('Today header and progress card at ${width.round()}dp', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        appState.stopTicker();
        tester.view.reset();
      });
      SharedPreferences.setMockInitialValues({'notifAsked': true});

      final now = DateTime.now();
      // the late-evening tasks below would already be overdue
      if (now.hour >= 23) {
        return;
      }
      final server = FakeServer();
      // two open tasks later today (the earlier one is "next up"), one overdue, one done
      DateTime today(int h) => DateTime(now.year, now.month, now.day, h, 30);
      server.addTask(
        'Evening walk',
        due: today(23).add(const Duration(minutes: 10)),
      );
      server.addTask(
        'Call the bank with a really long title that must not push the layout wider than the phone',
        due: today(23),
      );
      server.addTask('Old job', due: now.subtract(const Duration(days: 2)));
      final done = server.addTask('Finished job', due: today(0));
      done['status'] = 'completed';
      done['completedAt'] = today(0).toUtc().toIso8601String();

      await http.runWithClient(() async {
        await tester.pumpWidget(const TodoApp());
        appState.start();
        await settle(tester);

        expect(find.byKey(const ValueKey('greeting')), findsOneWidget);
        expect(find.textContaining('👋'), findsNothing);
        // date chips: the long date and the বঙ্গাব্দ/হিজরি line
        expect(find.byKey(const ValueKey('calendar-line')), findsOneWidget);
        // "Next up" shows the earliest open task of today, once
        expect(find.byKey(const ValueKey('next-up')), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('next-up')),
            matching: find.textContaining('Call the bank'),
          ),
          findsOneWidget,
        );
        expect(find.textContaining('overdue'), findsWidgets);
        expect(tester.takeException(), isNull);
      }, () => server.client());
    });
  }
}

import 'package:app/l10n/lang.dart';
import 'package:app/main.dart';
import 'package:app/models/models.dart';
import 'package:app/utils/task_status.dart';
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
  test('a task snoozed into the future is not missed', () {
    final now = DateTime(2026, 12, 22, 20, 30);
    Task t({DateTime? snoozed, bool done = false}) => Task(
      id: 'a',
      title: 'T',
      dueAt: now.subtract(const Duration(minutes: 20)),
      remindBefore: 0,
      priority: 'medium',
      completed: done,
      snoozedUntil: snoozed,
    );
    expect(t().missedAt(now), isTrue);
    expect(
      t(snoozed: now.add(const Duration(minutes: 21))).missedAt(now),
      isFalse,
    );
    expect(
      t(snoozed: now.subtract(const Duration(minutes: 1))).missedAt(now),
      isTrue,
      reason: 'the snooze ran out',
    );
    expect(t(done: true).missedAt(now), isFalse);
  });

  testWidgets(
    'Today shows a snoozed past-due task with an amber snooze chip, not as overdue',
    (tester) async {
      tester.view.physicalSize = const Size(412, 1200);
      tester.view.devicePixelRatio = 1;
      SharedPreferences.setMockInitialValues({'notifAsked': true});
      appState.resetForTest();
      appLang.value = AppLang.bn;
      addTearDown(() {
        appState.stopTicker();
        appState.resetForTest();
        appLang.value = AppLang.en;
        tester.view.reset();
      });
      final server = FakeServer();
      final until = DateTime.now().add(const Duration(minutes: 30));
      server.addTask(
        'Pay the rent',
        due: DateTime.now().subtract(const Duration(minutes: 20)),
      )['snoozedUntil'] = until
          .toUtc()
          .toIso8601String();
      server.addTask(
        'Call mum',
        due: DateTime.now().subtract(const Duration(hours: 1)),
      );

      await http.runWithClient(() async {
        await tester.pumpWidget(const TodoApp());
        appState.start();
        await settle(tester, 2500);
        expect(appState.missed.map((t) => t.title), ['Call mum']);
        expect(
          appState.tasks
              .firstWhere((t) => t.title == 'Pay the rent')
              .isSnoozed(DateTime.now()),
          isTrue,
        );
        expect(find.byKey(const ValueKey('snooze-chip')), findsOneWidget);
        expect(find.textContaining('স্নুজ · '), findsOneWidget);
        // only the really missed task carries "মিস"
        expect(find.textContaining('মিস · '), findsOneWidget);
        expect(tester.takeException(), isNull);
      }, () => server.client());
    },
  );
}

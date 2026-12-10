import 'package:app/l10n/lang.dart';
import 'package:app/main.dart';
import 'package:app/models/models.dart';
import 'package:app/screens/weekly_report_screen.dart';
import 'package:app/state/app_state.dart';
import 'package:app/utils/weekly_report.dart';
import 'package:flutter/foundation.dart' show Uint8List;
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

var _id = 0;
Task done(DateTime due, DateTime at) => Task(
  id: 'd${_id++}',
  title: 'secret task name',
  dueAt: due,
  remindBefore: 0,
  priority: 'medium',
  completed: true,
  completedAt: at,
);
Task pending(DateTime due) => Task(
  id: 'p${_id++}',
  title: 'secret',
  dueAt: due,
  remindBefore: 0,
  priority: 'medium',
  completed: false,
);

void main() {
  // Thursday 10 Dec 2026, evening
  final now = DateTime(2026, 12, 10, 20);
  DateTime day(int d, [int h = 10]) => DateTime(2026, 12, d, h);

  group('the numbers', () {
    test('last 7 days: done, on time, best day, missed, last week', () {
      final tasks = [
        done(day(10), day(10, 9)), // on time
        done(day(9), day(9, 11)), // late
        done(day(9), day(9, 9)),
        done(day(9), day(9, 9)),
        done(day(4), day(4, 9)), // first day of the week
        done(day(3), day(3, 9)), // last week
        done(day(1), day(1, 9)), // last week
        pending(day(8)), // missed this week
        pending(day(1)), // missed, but last week
        pending(day(11)), // tomorrow: not missed
      ];
      final r = weeklyReport(tasks, now);
      expect(r.from, DateTime(2026, 12, 4));
      expect(r.to, DateTime(2026, 12, 10));
      expect(r.done, 5);
      expect(r.onTimeRate, 80);
      expect(r.previousWeekDone, 2);
      expect(r.changeFromLastWeek, 3);
      expect(r.missed, 1);
      expect(r.bestDay, DateTime(2026, 12, 9));
      expect(r.perDay.length, 7);
      expect(r.perDay.last.count, 1);
      expect(r.streak, 2);
    });

    test('an empty week', () {
      final r = weeklyReport(const [], now);
      expect(r.done, 0);
      expect(r.onTimeRate, isNull);
      expect(r.bestDay, isNull);
      expect(reportHeadline(r), contains('fresh start'));
    });

    test('date range and headline wording', () {
      final r = weeklyReport(const [], now);
      expect(weekRangeLabel(r), 'Dec 4–10');
      final early = weeklyReport(const [], DateTime(2026, 12, 2));
      expect(weekRangeLabel(early), 'Nov 26 – Dec 2');
      appLang.value = AppLang.bn;
      addTearDown(() => appLang.value = AppLang.en);
      expect(weekRangeLabel(r), '৪–১০ ডিসেম্বর');
      expect(weekRangeLabel(early), '২৬ নভেম্বর – ২ ডিসেম্বর');
    });

    test('headlines: a 7-day streak, an on-time week, a better week', () {
      final streak = weeklyReport([
        for (var d = 4; d <= 10; d++) done(day(d), day(d, 9)),
      ], now);
      expect(reportHeadline(streak), contains('7 days in a row'));
      final onTime = weeklyReport([
        for (var i = 0; i < 10; i++) done(day(9), day(9, 9)),
      ], now);
      expect(reportHeadline(onTime), contains('all on time'));
      final better = weeklyReport([
        done(day(3), day(3, 9)),
        done(day(9), day(9, 11)),
        done(day(9), day(9, 11)),
      ], now);
      expect(reportHeadline(better), contains('Better than last week'));
    });

    test('share text has the count and the store link, never a task name', () {
      final r = weeklyReport([done(day(10), day(10, 9))], now);
      final s = reportShareText(r, 'https://play.google.com/x');
      expect(s, contains('1 task'));
      expect(s, contains('https://play.google.com/x'));
      expect(s, isNot(contains('secret')));
    });
  });

  group('screen', () {
    late DateTime Function() pinned;
    setUp(() {
      pinned = AppState.clock;
      AppState.clock = DateTime
          .now; // the report is about the real "this week" of the seeded tasks
    });
    tearDown(() => AppState.clock = pinned);

    Future<FakeServer> boot(
      WidgetTester tester, {
      Size size = const Size(412, 915),
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        appState.stopTicker();
        tester.view.reset();
      });
      SharedPreferences.setMockInitialValues({'notifAsked': true});
      await appState.loadSettings();
      final server = FakeServer();
      final n = DateTime.now();
      for (var i = 0; i < 3; i++) {
        final t = server.addTask(
          'private $i',
          due: n.subtract(Duration(hours: i + 1)),
        );
        t['status'] = 'completed';
        t['completedAt'] = n
            .subtract(Duration(hours: i + 2))
            .toUtc()
            .toIso8601String();
      }
      return server;
    }

    testWidgets('from Completed: the card shows the week and shares a PNG', (
      tester,
    ) async {
      final real = shareReportImage;
      addTearDown(() => shareReportImage = real);
      Uint8List? png;
      String? text;
      shareReportImage = (bytes, name, t) async {
        png = bytes;
        text = t;
        return true;
      };
      final server = await boot(tester);
      await http.runWithClient(() async {
        await tester.pumpWidget(const TodoApp());
        appState.start();
        await settle(tester, 2500);
        await tester.tap(find.byKey(const ValueKey('open-completed')));
        await settle(tester, 1200);
        await tester.tap(find.byKey(const ValueKey('open-weekly-report')));
        await settle(tester, 1200);
        expect(find.byKey(const ValueKey('report-card')), findsOneWidget);
        expect(
          tester.widget<Text>(find.byKey(const ValueKey('report-done'))).data,
          '3',
        );
        expect(
          find.textContaining('private'),
          findsNothing,
        ); // no task names on the card
        expect(
          find.byKey(const ValueKey('report-name')),
          findsNothing,
        ); // a guest has no name

        await tester.runAsync(() async {
          await tester.tap(find.byKey(const ValueKey('report-share')));
          for (var i = 0; i < 50 && png == null; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 100));
            await tester.pump();
          }
        });
        expect(png, isNotNull);
        expect(png!.sublist(1, 4), [0x50, 0x4E, 0x47]); // "PNG"
        expect(text, contains('3 tasks'));
        expect(tester.takeException(), isNull);
      }, () => server.client());
    });

    testWidgets('Bangla at 360dp fits', (tester) async {
      final server = await boot(tester, size: const Size(360, 700));
      addTearDown(() => appLang.value = AppLang.en);
      await http.runWithClient(() async {
        await tester.pumpWidget(const TodoApp());
        appState.start();
        await settle(tester, 2500);
        appLang.value = AppLang.bn;
        await settle(tester, 300);
        openWeeklyReport(navigatorKey.currentContext!);
        await settle(tester, 1200);
        expect(find.text('আমার সপ্তাহ'), findsOneWidget);
        expect(find.text('টি কাজ শেষ'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }, () => server.client());
    });
  });
}

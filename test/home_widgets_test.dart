import 'dart:convert';

import 'package:app/main.dart';
import 'package:app/models/models.dart';
import 'package:app/services/device_platform.dart';
import 'package:app/services/home_widgets.dart';
import 'package:app/state/app_state.dart';
import 'package:app/utils/prayer_anchor.dart';
import 'package:app/utils/prayer_times.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'alarm_fakes.dart';
import 'fake_backend.dart';

Future<void> settle(WidgetTester t, [int ms = 1500]) async {
  for (var i = 0; i < ms ~/ 100; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

Task task(String title, DateTime due, {bool done = false, String? anchor}) =>
    Task(
      id: title,
      title: title,
      dueAt: due,
      remindBefore: 0,
      priority: 'medium',
      completed: done,
      anchor: anchor,
    );

void main() {
  final dhaka = districtById('dhaka');

  group('widget data', () {
    final now = DateTime(2026, 12, 10, 10);
    DateTime at(int day, int h) => DateTime(2026, 12, day, h);

    test('today and tomorrow: pending tasks in time order, done count, at most 5 rows', () {
      final tasks = [
        task('late one', at(10, 9)),
        task('evening', at(10, 19)),
        task('done', at(10, 8), done: true),
        for (var i = 0; i < 5; i++) task('extra $i', at(10, 20)),
        task('tomorrow', at(11, 9)),
        task('next week', at(17, 9)),
      ];
      final d = buildWidgetData(
        now: now,
        tasks: tasks,
        district: dhaka,
        hijriAdjust: -1,
        ramadanOn: true,
      );
      final days = d['days'] as Map<String, dynamic>;
      expect(days.keys, ['2026-12-10', '2026-12-11']);
      final today = days['2026-12-10'] as Map<String, dynamic>;
      final rows = (today['tasks'] as List).cast<Map<String, dynamic>>();
      expect(rows.length, kWidgetTaskRows);
      expect(rows.first['title'], 'late one');
      expect(rows[1]['title'], 'evening');
      expect(rows.first['at'], at(10, 9).millisecondsSinceEpoch);
      expect(today['progress'], '1 of 8 done');
      expect(today['more'], '+2 more');
      final tomorrow = days['2026-12-11'] as Map<String, dynamic>;
      expect((tomorrow['tasks'] as List).single['title'], 'tomorrow');
      expect(tomorrow['more'], '');
    });

    test('an empty day, and a finished one', () {
      final d = buildWidgetData(
        now: now,
        tasks: [task('done', at(11, 8), done: true)],
        district: dhaka,
        hijriAdjust: -1,
        ramadanOn: true,
      );
      final days = d['days'] as Map<String, dynamic>;
      expect(days['2026-12-10']['progress'], 'Nothing planned');
      expect(days['2026-12-10']['empty'], contains('+ New'));
      expect(days['2026-12-11']['empty'], 'All done for today 🎉');
    });

    test(
      'a prayer-anchored task shows its prayer instead of the clock time',
      () {
        final due = const PrayerAnchor(
          Prayer.asr,
          AnchorWhen.after,
        ).timeOn(at(10, 0), dhaka);
        final d = buildWidgetData(
          now: now,
          tasks: [task('call mom', due, anchor: 'asr:after')],
          district: dhaka,
          hijriAdjust: -1,
          ramadanOn: true,
        );
        expect(d['days']['2026-12-10']['tasks'][0]['time'], 'After Asr');
      },
    );

    test('outside Ramadan: the five prayers in order', () {
      final d = buildWidgetData(
        now: now,
        tasks: const [],
        district: dhaka,
        hijriAdjust: -1,
        ramadanOn: true,
      );
      final day = d['days']['2026-12-10'] as Map<String, dynamic>;
      expect(day['prayerTitle'], 'Prayer times · Dhaka');
      final rows = (day['prayers'] as List).cast<Map<String, dynamic>>();
      expect(rows.map((r) => r['label']), [
        'Fajr',
        'Dhuhr',
        'Asr',
        'Maghrib',
        'Isha',
      ]);
      for (var i = 1; i < rows.length; i++) {
        expect((rows[i]['at'] as int) > (rows[i - 1]['at'] as int), isTrue);
      }
    });

    test('during Ramadan: Sehri and Iftar (unless Ramadan mode is off)', () {
      final ramadanDay = DateTime(2026, 3, 1, 10);
      final d = buildWidgetData(
        now: ramadanDay,
        tasks: const [],
        district: dhaka,
        hijriAdjust: -1,
        ramadanOn: true,
      );
      final day = d['days']['2026-03-01'] as Map<String, dynamic>;
      expect(day['prayerTitle'], 'Ramadan 11 · Dhaka');
      expect((day['prayers'] as List).map((r) => r['label']), [
        'Sehri ends',
        'Iftar',
      ]);
      final off = buildWidgetData(
        now: ramadanDay,
        tasks: const [],
        district: dhaka,
        hijriAdjust: -1,
        ramadanOn: false,
      );
      expect((off['days']['2026-03-01']['prayers'] as List).length, 5);
    });
  });

  group('on the phone', () {
    late FakeDevice device;
    late DevicePlatform realDevice;
    setUp(() {
      realDevice = DevicePlatform.instance;
      device = FakeDevice();
      DevicePlatform.instance = device;
    });
    tearDown(() => DevicePlatform.instance = realDevice);

    Future<FakeServer> boot(WidgetTester tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        appState.stopTicker();
        tester.view.reset();
      });
      SharedPreferences.setMockInitialValues({'notifAsked': true});
      await appState.loadSettings();
      return FakeServer();
    }

    testWidgets(
      'the app sends the widgets today’s tasks, and again after a change',
      (tester) async {
        final server = await boot(tester);
        // the suite pins Ramadan mode's clock far from Ramadan; this test needs the real "today"
        final pinned = AppState.clock;
        AppState.clock = DateTime.now;
        addTearDown(() => AppState.clock = pinned);
        server.addTask(
          'Pay the bill',
          due: DateTime.now().add(const Duration(minutes: 30)),
        );
        await http.runWithClient(() async {
          await tester.pumpWidget(const TodoApp());
          appState.start();
          await settle(tester, 2500);
          expect(device.widgetUpdates, isNotEmpty);
          expect(device.widgetUpdates.last, contains('Pay the bill'));
          final before = device.widgetUpdates.length;
          await appState.addTask(
            title: 'Buy rice',
            dueAt: DateTime.now().add(const Duration(minutes: 40)),
          );
          await settle(tester, 800);
          expect(device.widgetUpdates.length, greaterThan(before));
          final data =
              jsonDecode(device.widgetUpdates.last) as Map<String, dynamic>;
          expect(jsonEncode(data['days']), contains('Buy rice'));
        }, () => server.client());
      },
    );

    testWidgets('“+ New” on the widget opens the new-task form', (
      tester,
    ) async {
      device.widgetAction = 'new_task';
      final server = await boot(tester);
      await http.runWithClient(() async {
        await tester.pumpWidget(const TodoApp());
        appState.start();
        await settle(tester, 2500);
        expect(find.text('Save task'), findsOneWidget);
      }, () => server.client());
    });

    testWidgets('the prayer widget opens Prayer times (outside Ramadan)', (
      tester,
    ) async {
      device.widgetAction = 'prayer';
      final server = await boot(tester);
      await http.runWithClient(() async {
        await tester.pumpWidget(const TodoApp());
        appState.start();
        await settle(tester, 2500);
        expect(find.byKey(const ValueKey('next-prayer')), findsOneWidget);
        expect(tester.takeException(), isNull);
      }, () => server.client());
    });
  });
}

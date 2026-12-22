import 'package:app/l10n/lang.dart';
import 'package:app/main.dart';
import 'package:app/models/models.dart';
import 'package:app/screens/alarm_screen.dart';
import 'package:app/services/device_platform.dart';
import 'package:app/services/notification_service.dart';
import 'package:app/services/snooze.dart';
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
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

Task task(String priority) => Task(
  id: 't',
  title: 'x',
  dueAt: DateTime(2027),
  remindBefore: 0,
  priority: priority,
  completed: false,
);

void main() {
  group('payload', () {
    test(
      'a full-screen alarm carries exactly "fs":1 (MainActivity looks for it)',
      () {
        final p = snoozePayload(
          taskId: 'a',
          title: 'Call',
          body: 'It’s time!',
          fullScreen: true,
        );
        expect(p, contains('"fs":1'));
        expect(
          snoozePayload(taskId: 'a', title: 'Call', body: ''),
          isNot(contains('fs')),
        );
        expect(
          sehriPayload(title: 'Sehri', body: 'ends 4:58'),
          contains('"fs":1'),
        );
      },
    );

    test('parse: task, Sehri, and anything else', () {
      final a = parseFullScreenAlarm(
        snoozePayload(
          taskId: 'a',
          title: 'Call',
          body: 'now',
          fullScreen: true,
        ),
        notificationId: 7,
      )!;
      expect(a.taskId, 'a');
      expect(a.title, 'Call');
      expect(a.notificationId, 7);
      expect(a.isSehri, isFalse);
      final s = parseFullScreenAlarm(sehriPayload(title: 'Sehri', body: 'b'))!;
      expect(s.isSehri, isTrue);
      expect(
        parseFullScreenAlarm(snoozePayload(taskId: 'a', title: 'x', body: '')),
        isNull,
      );
      expect(parseFullScreenAlarm('plan:tomorrow'), isNull);
      expect(parseFullScreenAlarm(null), isNull);
    });

    test('a snoozed full-screen alarm stays full-screen', () {
      final r = parseSnoozeResponse(
        actionId: snoozeActionId(10),
        payload: snoozePayload(
          taskId: 'a',
          title: 'x',
          body: '',
          fullScreen: true,
        ),
      )!;
      expect(r.fullScreen, isTrue);
    });
  });

  group('which alarms', () {
    test('urgent = high priority; all; off', () {
      expect(isFullScreenFor(task('high'), FullScreenMode.important), isTrue);
      expect(
        isFullScreenFor(task('medium'), FullScreenMode.important),
        isFalse,
      );
      expect(isFullScreenFor(task('low'), FullScreenMode.all), isTrue);
      expect(isFullScreenFor(task('high'), FullScreenMode.off), isFalse);
      expect(parseFullScreenMode(null), FullScreenMode.all);
      expect(parseFullScreenMode('all'), FullScreenMode.all);
      expect(parseFullScreenMode('nonsense'), FullScreenMode.all);
    });
  });

  group('alarm screen', () {
    late FakeDevice device;
    late DevicePlatform realDevice;
    setUp(() {
      realDevice = DevicePlatform.instance;
      device = FakeDevice();
      DevicePlatform.instance = device;
    });
    tearDown(() => DevicePlatform.instance = realDevice);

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
      return FakeServer();
    }

    Future<void> start(WidgetTester tester) async {
      await tester.pumpWidget(const TodoApp());
      appState.start();
      await settle(tester, 2500);
    }

    testWidgets(
      'Done ticks the task off, and the app leaves the lock screen again',
      (tester) async {
        final server = await boot(tester);
        final t = server.addTask(
          'Take medicine',
          due: DateTime.now().subtract(const Duration(minutes: 1)),
        );
        await http.runWithClient(() async {
          await start(tester);
          showFullScreenAlarm(
            FullScreenAlarm(
              taskId: t['id'] as String,
              title: '⏰ Take medicine',
              body: 'It’s time!',
              notificationId: 5,
            ),
          );
          await settle(tester, 800);
          expect(find.byKey(const ValueKey('alarm-screen')), findsOneWidget);
          expect(find.text('Take medicine'), findsWidgets);
          expect(find.byKey(const ValueKey('alarm-clock')), findsOneWidget);
          // light status-bar icons on the dark background
          expect(
            find.ancestor(
              of: find.byKey(const ValueKey('alarm-screen')),
              matching: find.byWidgetPredicate(
                (w) =>
                    w is AnnotatedRegion<SystemUiOverlayStyle> &&
                    w.value == SystemUiOverlayStyle.light,
              ),
            ),
            findsOneWidget,
          );
          expect(device.lockScreenCalls, [true]);

          await tester.tap(find.byKey(const ValueKey('alarm-done')));
          await settle(tester, 1500);
          expect(find.byKey(const ValueKey('alarm-screen')), findsNothing);
          expect(
            server.tasks.singleWhere((x) => x['id'] == t['id'])['status'],
            'completed',
          );
          expect(device.lockScreenCalls.last, isFalse);
          expect(tester.takeException(), isNull);
        }, () => server.client());
      },
    );

    testWidgets('Snooze keeps it pending and rings again later', (
      tester,
    ) async {
      final server = await boot(tester);
      final t = server.addTask(
        'Call office',
        due: DateTime.now().add(const Duration(minutes: 1)),
      );
      await http.runWithClient(() async {
        await start(tester);
        showFullScreenAlarm(
          FullScreenAlarm(
            taskId: t['id'] as String,
            title: 'Call office',
            body: '',
          ),
        );
        await settle(tester, 800);
        await tester.tap(find.byKey(const ValueKey('alarm-snooze')));
        await settle(tester, 1500);
        expect(find.byKey(const ValueKey('alarm-screen')), findsNothing);
        final local = appState.taskById(t['id'] as String)!;
        expect(local.completed, isFalse);
        expect(local.isSnoozed(DateTime.now()), isTrue);
      }, () => server.client());
    });

    testWidgets('Stop, and the back button, just silence it', (tester) async {
      final server = await boot(tester);
      final t = server.addTask(
        'Bazar',
        due: DateTime.now().add(const Duration(minutes: 1)),
      );
      await http.runWithClient(() async {
        await start(tester);
        showFullScreenAlarm(
          FullScreenAlarm(taskId: t['id'] as String, title: 'Bazar', body: ''),
        );
        await settle(tester, 800);
        await tester.tap(find.byKey(const ValueKey('alarm-stop')));
        await settle(tester, 800);
        expect(find.byKey(const ValueKey('alarm-screen')), findsNothing);
        expect(appState.taskById(t['id'] as String)!.completed, isFalse);

        showFullScreenAlarm(
          FullScreenAlarm(taskId: t['id'] as String, title: 'Bazar', body: ''),
        );
        await settle(tester, 800);
        expect(find.byKey(const ValueKey('alarm-screen')), findsOneWidget);
        await tester.binding.handlePopRoute();
        await settle(tester, 800);
        expect(find.byKey(const ValueKey('alarm-screen')), findsNothing);
        expect(tester.takeException(), isNull);
      }, () => server.client());
    });

    testWidgets('Sehri: "I’m up" closes it; no task involved', (tester) async {
      final server = await boot(tester);
      await http.runWithClient(() async {
        await start(tester);
        showFullScreenAlarm(
          const FullScreenAlarm(
            title: '🌙 Time for Sehri',
            body: 'Sehri ends at 4:58 AM · Dhaka',
          ),
        );
        await settle(tester, 800);
        expect(find.text('I’m up'), findsOneWidget);
        expect(find.byKey(const ValueKey('alarm-stop')), findsNothing);
        await tester.tap(find.byKey(const ValueKey('alarm-done')));
        await settle(tester, 800);
        expect(find.byKey(const ValueKey('alarm-screen')), findsNothing);
      }, () => server.client());
    });

    testWidgets('Bangla at 360dp fits', (tester) async {
      final server = await boot(tester, size: const Size(360, 640));
      addTearDown(() => appLang.value = AppLang.en);
      await http.runWithClient(() async {
        await start(tester);
        appLang.value = AppLang.bn;
        await settle(tester, 400);
        showFullScreenAlarm(
          const FullScreenAlarm(
            taskId: 'x',
            title: 'আম্মুর ওষুধ খাওয়ানো আর ডাক্তারের সাথে কথা বলা, রিপোর্ট নিয়ে যাওয়া',
            body: 'সময় হয়েছে!',
          ),
        );
        await settle(tester, 800);
        expect(find.text('হয়ে গেছে'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }, () => server.client());
    });

    testWidgets(
      'Settings: choose “All tasks”; a missing permission is pointed out',
      (tester) async {
        device.fullScreenAllowed = false;
        final server = await boot(tester, size: const Size(412, 1400));
        await http.runWithClient(() async {
          await start(tester);
          appState.tabRequest.value = 3;
          await settle(tester, 800);
          await tester.dragUntilVisible(
            find.byKey(const ValueKey('fullscreen-row')),
            find.byType(Scrollable).first,
            const Offset(0, -300),
          );
          await tester.ensureVisible(
            find.byKey(const ValueKey('fullscreen-row')),
          );
          await settle(tester, 300);
          expect(
            find.text('Needs permission — tap, then allow'),
            findsOneWidget,
          );
          expect(find.text('All tasks'), findsOneWidget);
          await tester.tap(find.byKey(const ValueKey('fullscreen-row')));
          await settle(tester, 800);
          await tester.tap(find.text('Urgent tasks').last);
          await settle(tester, 800);
          expect(appState.fullScreenMode, FullScreenMode.important);
          await appState.setFullScreenMode(
            FullScreenMode.all,
          ); // the prefs instance outlives the test
        }, () => server.client());
      },
    );
  });
}

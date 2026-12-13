import 'package:app/l10n/lang.dart';
import 'package:app/main.dart';
import 'package:app/screens/alarm_reliability_screen.dart';
import 'package:app/services/alarm_test.dart';
import 'package:app/services/device_platform.dart';
import 'package:app/services/notification_service.dart';
import 'package:app/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'alarm_fakes.dart';

Future<void> pumpFor(WidgetTester t, [int ms = 500]) async {
  for (var i = 0; i < ms ~/ 100; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  late FakeDevice device;
  late FakeAlarmBackend backend;
  late AlarmTestController controller;
  late DateTime now;
  var requested = 0;
  ({bool? notifications, bool? exactAlarms}) perm = (
    notifications: true,
    exactAlarms: true,
  );

  setUp(() async {
    SharedPreferences.setMockInitialValues({'notifAsked': true});
    appState.resetForTest();
    now = DateTime(2026, 12, 2, 10);
    device = FakeDevice(battery: true);
    DevicePlatform.instance = device;
    backend = FakeAlarmBackend(() => now);
    controller = AlarmTestController(
      prefs: await SharedPreferences.getInstance(),
      backend: backend,
      clock: () => now,
    );
    requested = 0;
    perm = (notifications: true, exactAlarms: true);
    NotificationService.instance.permissionStatusOverride = () async => perm;
    NotificationService.instance.requestPermissionsOverride = () async {
      requested++;
    };
  });

  tearDown(() {
    NotificationService.instance.permissionStatusOverride = null;
    NotificationService.instance.requestPermissionsOverride = null;
    appLang.value = AppLang.en;
  });

  Future<void> open(
    WidgetTester tester, {
    Size size = const Size(360, 800),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        scaffoldMessengerKey: messengerKey,
        theme: buildTheme(Brightness.light),
        home: AlarmReliabilityScreen(controller: controller),
      ),
    );
    await pumpFor(tester, 800);
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox()); // stops the screen's timer
    controller.dispose();
  }

  Future<void> scrollTo(WidgetTester tester, Finder f) async {
    await tester.scrollUntilVisible(
      f,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await pumpFor(tester, 200);
  }

  group('checklist', () {
    testWidgets('everything fine → three ticks and no fix buttons', (
      tester,
    ) async {
      await open(tester);
      expect(find.byKey(const ValueKey('check-notifications')), findsOneWidget);
      expect(find.byKey(const ValueKey('check-exact')), findsOneWidget);
      expect(find.byKey(const ValueKey('check-battery')), findsOneWidget);
      expect(find.text('Allowed'), findsNWidgets(2));
      expect(find.text('Not limited'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('check-notifications-fix')),
        findsNothing,
      );
      expect(find.byKey(const ValueKey('check-exact-fix')), findsNothing);
      expect(find.byKey(const ValueKey('check-battery-fix')), findsNothing);
      await close(tester);
    });

    testWidgets('each problem has its own fix button', (tester) async {
      perm = (notifications: false, exactAlarms: false);
      device.battery = false;
      await open(tester);
      expect(find.text('Not allowed'), findsNWidgets(2));
      expect(find.text('May be limited'), findsOneWidget);

      // notifications: asks the system first, then (still blocked) opens the app's notification settings
      await tester.tap(find.byKey(const ValueKey('check-notifications-fix')));
      await pumpFor(tester, 300);
      expect(requested, 1);
      expect(device.opened, contains('notifications'));

      await tester.tap(find.byKey(const ValueKey('check-exact-fix')));
      await pumpFor(tester, 200);
      expect(device.opened, contains('exact'));

      await tester.tap(find.byKey(const ValueKey('check-battery-fix')));
      await pumpFor(tester, 200);
      expect(device.opened, contains('battery'));
      await close(tester);
    });

    testWidgets('granting after the system prompt does not open settings', (
      tester,
    ) async {
      perm = (notifications: false, exactAlarms: true);
      NotificationService.instance.requestPermissionsOverride = () async {
        requested++;
        perm = (
          notifications: true,
          exactAlarms: true,
        ); // the user tapped Allow
      };
      await open(tester);
      await tester.tap(find.byKey(const ValueKey('check-notifications-fix')));
      await pumpFor(tester, 400);
      expect(requested, 1);
      expect(device.opened, isNot(contains('notifications')));
      expect(
        find.byKey(const ValueKey('check-notifications-fix')),
        findsNothing,
      );
      await close(tester);
    });

    testWidgets(
      'rows the phone cannot report are left out (iOS, older Android)',
      (tester) async {
        perm = (notifications: true, exactAlarms: null);
        device.battery = null;
        await open(tester);
        expect(find.byKey(const ValueKey('check-exact')), findsNothing);
        expect(find.byKey(const ValueKey('check-battery')), findsNothing);
        expect(
          find.byKey(const ValueKey('check-notifications')),
          findsOneWidget,
        );
        await close(tester);
      },
    );
  });

  group('steps for this phone', () {
    testWidgets('a Tecno phone gets the Tecno steps and an Autostart button', (
      tester,
    ) async {
      await open(tester);
      await scrollTo(tester, find.byKey(const ValueKey('steps-title')));
      expect(find.text('Tecno · Infinix · itel · CK7n'), findsOneWidget);
      expect(find.textContaining('Phone Master'), findsOneWidget);
      expect(find.byKey(const ValueKey('step-0')), findsOneWidget);
      expect(find.byKey(const ValueKey('open-autostart')), findsOneWidget);
      await close(tester);
    });

    for (final (m, b, title, snippet) in const [
      ('Xiaomi', 'Redmi', 'Xiaomi · Redmi · POCO', 'Battery saver'),
      ('realme', 'realme', 'Realme · Oppo · OnePlus', 'Allow auto-launch'),
      ('vivo', 'vivo', 'Vivo · iQOO', 'Background power consumption'),
      ('samsung', 'samsung', 'Samsung', 'Never sleeping apps'),
      ('HUAWEI', 'HUAWEI', 'Huawei · Honor', 'App launch'),
      ('Google', 'google', 'Google Pixel and similar phones', 'Unrestricted'),
      ('Walton', 'Walton', 'Your phone', 'Autostart'),
    ]) {
      testWidgets('$m phone → "$title"', (tester) async {
        device.info = DeviceInfo(manufacturer: m, brand: b);
        await open(tester);
        await scrollTo(tester, find.byKey(const ValueKey('steps-title')));
        expect(
          tester.widget<Text>(find.byKey(const ValueKey('steps-title'))).data,
          startsWith(title),
        );
        expect(find.textContaining(snippet), findsWidgets);
        await close(tester);
      });
    }

    testWidgets('stock Android has no Autostart button', (tester) async {
      device.info = const DeviceInfo(manufacturer: 'Google', brand: 'google');
      await open(tester);
      await scrollTo(tester, find.byKey(const ValueKey('open-battery')));
      expect(find.byKey(const ValueKey('open-autostart')), findsNothing);
      await close(tester);
    });

    testWidgets('the user can look at another phone\'s steps', (tester) async {
      await open(tester);
      await scrollTo(tester, find.byKey(const ValueKey('family-samsung')));
      await tester.tap(find.byKey(const ValueKey('family-samsung')));
      await pumpFor(tester, 300);
      expect(find.textContaining('Never sleeping apps'), findsOneWidget);
      expect(find.textContaining('Phone Master'), findsNothing);
      await close(tester);
    });

    testWidgets(
      'a phone without a direct Autostart page falls back to app settings',
      (tester) async {
        device.hasAutostartPage = false;
        await open(tester);
        await scrollTo(tester, find.byKey(const ValueKey('open-autostart')));
        await tester.tap(find.byKey(const ValueKey('open-autostart')));
        await pumpFor(tester, 300);
        expect(device.opened, ['autostart', 'app']);
        await close(tester);
      },
    );

    testWidgets('Bangla: Bangla title, steps and buttons', (tester) async {
      appLang.value = AppLang.bn;
      await open(tester);
      expect(find.text('অ্যালার্ম ঠিকমতো বাজবে তো?'), findsOneWidget);
      expect(find.text('অ্যালার্ম টেস্ট করুন'), findsWidgets);
      await scrollTo(tester, find.byKey(const ValueKey('steps-title')));
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('steps-title'))).data,
        startsWith('টেকনো'),
      );
      expect(
        find.textContaining('সেটিংস → অ্যাপস → গোছানো লাইফ'),
        findsWidgets,
      );
      expect(tester.takeException(), isNull);
      await close(tester);
    });
  });

  group('Test my alarm', () {
    testWidgets('start → countdown → cancel', (tester) async {
      await open(tester);
      await tester.tap(find.byKey(const ValueKey('test-start')));
      await pumpFor(tester, 400);
      expect(backend.scheduled, [const Duration(minutes: 1)]);
      expect(find.byKey(const ValueKey('test-countdown')), findsOneWidget);
      expect(find.text('1:00'), findsOneWidget);
      expect(find.textContaining('Lock your screen'), findsWidgets);

      now = now.add(const Duration(seconds: 20));
      await pumpFor(tester, 1100);
      expect(find.text('0:40'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('test-cancel')));
      await pumpFor(tester, 500);
      expect(backend.cancels, 1);
      expect(find.byKey(const ValueKey('test-start')), findsOneWidget);
      expect(find.byKey(const ValueKey('test-last')), findsNothing);
      await close(tester);
    });

    testWidgets('the alarm rang → "Alarm worked ✓" and the result is kept', (
      tester,
    ) async {
      await open(tester);
      await tester.tap(find.byKey(const ValueKey('test-start')));
      await pumpFor(tester, 400);
      now = now.add(const Duration(seconds: 61));
      backend.wasDelivered = true;
      await pumpFor(tester, 1200);
      expect(find.text('Alarm worked ✓'), findsOneWidget);
      expect(find.byKey(const ValueKey('test-start')), findsOneWidget);
      expect(controller.last?.ok, isTrue);
      expect(find.byKey(const ValueKey('test-failed-hint')), findsNothing);
      await close(tester);
    });

    testWidgets(
      'it could not be seen → asks; "No" shows the failure and points to the steps',
      (tester) async {
        await open(tester);
        await tester.tap(find.byKey(const ValueKey('test-start')));
        await pumpFor(tester, 400);
        now = now.add(const Duration(seconds: 100));
        await pumpFor(tester, 4200);
        expect(find.text('Did the alarm ring?'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('test-no')));
        await pumpFor(tester, 500);
        expect(find.text('Alarm did not ring'), findsOneWidget);
        expect(find.byKey(const ValueKey('test-failed-hint')), findsOneWidget);
        expect(controller.last?.ok, isFalse);
        await close(tester);
      },
    );

    testWidgets('it could not be seen but the user heard it → "Yes"', (
      tester,
    ) async {
      await open(tester);
      await tester.tap(find.byKey(const ValueKey('test-start')));
      await pumpFor(tester, 400);
      now = now.add(const Duration(seconds: 100));
      await pumpFor(tester, 4200);
      await tester.tap(find.byKey(const ValueKey('test-yes')));
      await pumpFor(tester, 500);
      expect(find.text('Alarm worked ✓'), findsOneWidget);
      await close(tester);
    });

    testWidgets('a device that cannot ring alarms says so', (tester) async {
      backend.available = false;
      await open(tester);
      await tester.tap(find.byKey(const ValueKey('test-start')));
      await pumpFor(tester, 500);
      expect(find.textContaining('aren\'t available'), findsOneWidget);
      expect(find.byKey(const ValueKey('test-start')), findsOneWidget);
      await close(tester);
    });

    testWidgets('earlier results are listed, newest first', (tester) async {
      await open(tester);
      for (final ok in [false, true]) {
        await tester.tap(find.byKey(const ValueKey('test-start')));
        await pumpFor(tester, 300);
        now = now.add(const Duration(seconds: 100));
        await pumpFor(tester, 4200);
        await tester.tap(find.byKey(Key(ok ? 'test-yes' : 'test-no')));
        await pumpFor(tester, 400);
        now = now.add(const Duration(minutes: 5));
      }
      await scrollTo(tester, find.byKey(const ValueKey('test-last')));
      expect(find.text('Alarm worked ✓'), findsOneWidget);
      expect(find.text('Alarm did not ring'), findsOneWidget);
      await close(tester);
    });
  });

  testWidgets('opening the screen dismisses the Today nudge for good', (
    tester,
  ) async {
    appState.alarmNudge.value = true;
    await open(tester);
    expect(appState.alarmNudge.value, isFalse);
    expect(
      (await SharedPreferences.getInstance()).getBool('alarmNudgeDismissed'),
      isTrue,
    );
    await close(tester);
  });

  testWidgets('narrow phone, large text, dark mode: no overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    appLang.value = AppLang.bn;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.4)),
          child: AlarmReliabilityScreen(controller: controller),
        ),
      ),
    );
    await pumpFor(tester, 800);
    for (final k in ['steps-card', 'test-card', 'status-card']) {
      await scrollTo(tester, find.byKey(ValueKey(k)));
    }
    expect(tester.takeException(), isNull);
    await close(tester);
  });
}

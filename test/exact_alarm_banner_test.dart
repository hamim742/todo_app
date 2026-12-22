import 'package:app/main.dart';
import 'package:app/services/device_platform.dart';
import 'package:app/services/notification_service.dart';
import 'package:app/utils/exact_alarm_banner.dart';
import 'package:app/utils/prayer_times.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'alarm_fakes.dart';
import 'fake_backend.dart';

Future<void> pumpFor(WidgetTester t, [int ms = 500]) async {
  for (var i = 0; i < ms ~/ 100; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  group('shouldShowExactAlarmBanner', () {
    final now = DateTime(2026, 12, 22, 10);

    test('shown when exact alarms are refused and something would ring', () {
      expect(
        shouldShowExactAlarmBanner(
          exactAllowed: false,
          hasReminder: true,
          dismissedAt: null,
          now: now,
        ),
        isTrue,
      );
    });

    test('never when allowed or unknown (iOS, web, old Android)', () {
      for (final allowed in [true, null]) {
        expect(
          shouldShowExactAlarmBanner(
            exactAllowed: allowed,
            hasReminder: true,
            dismissedAt: null,
            now: now,
          ),
          isFalse,
        );
      }
    });

    test('not without a reminder', () {
      expect(
        shouldShowExactAlarmBanner(
          exactAllowed: false,
          hasReminder: false,
          dismissedAt: null,
          now: now,
        ),
        isFalse,
      );
    });

    test('closed: away for a week, then back', () {
      bool at(Duration ago) => shouldShowExactAlarmBanner(
        exactAllowed: false,
        hasReminder: true,
        dismissedAt: now.subtract(ago),
        now: now,
      );
      expect(at(const Duration(hours: 1)), isFalse);
      expect(at(const Duration(days: 6, hours: 23)), isFalse);
      expect(at(exactBannerSnooze), isTrue);
      expect(at(const Duration(days: 30)), isTrue);
    });
  });

  group('Today banner', () {
    late FakeServer server;
    late FakeDevice device;
    bool? exact;

    setUp(() {
      server = FakeServer();
      // a brand that is not nudged, so only the exact-alarm banner is in play
      device = FakeDevice(
        info: const DeviceInfo(manufacturer: 'samsung', brand: 'samsung'),
      );
      DevicePlatform.instance = device;
      exact = false;
      NotificationService.instance.permissionStatusOverride = () async =>
          (notifications: true, exactAlarms: exact);
    });

    tearDown(() {
      NotificationService.instance.permissionStatusOverride = null;
    });

    Future<void> boot(
      WidgetTester tester, {
      Map<String, Object> prefs = const {},
      bool withTask = true,
    }) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      appState.resetForTest();
      SharedPreferences.setMockInitialValues({'notifAsked': true, ...prefs});
      await appState.loadSettings();
      addTearDown(() {
        appState.stopTicker();
        appState.resetForTest();
        tester.view.reset();
      });
      if (withTask) {
        server.addTask(
          'Pay the bill',
          due: DateTime.now().add(const Duration(hours: 3)),
        );
      }
      await tester.pumpWidget(const TodoApp());
      appState.start();
      await pumpFor(tester, 2500);
    }

    final banner = find.byKey(const ValueKey('exact-banner'));

    testWidgets('exact alarms refused + a reminder → the banner; tap opens '
        'the exact-alarm settings page', (tester) async {
      await http.runWithClient(() async {
        await boot(tester);
        expect(banner, findsOneWidget);
        expect(find.text('Allow alarms to ring on time'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('exact-banner-open')));
        await pumpFor(tester, 300);
        expect(device.opened, ['exact']);
      }, server.client);
    });

    testWidgets('allowed → no banner', (tester) async {
      exact = true;
      await http.runWithClient(() async {
        await boot(tester);
        expect(banner, findsNothing);
      }, server.client);
    });

    testWidgets('no reminder → no banner; a prayer alarm brings it', (
      tester,
    ) async {
      await http.runWithClient(() async {
        await boot(tester, withTask: false);
        expect(banner, findsNothing);
        await appState.setPrayerAlarm(Prayer.fajr, true);
        await pumpFor(tester, 600);
        expect(banner, findsOneWidget);
      }, server.client);
    });

    testWidgets('allowed in system settings → gone on resume, alarms re-set', (
      tester,
    ) async {
      await http.runWithClient(() async {
        await boot(tester);
        expect(banner, findsOneWidget);
        final runs = appState.syncRuns;
        exact = true;
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await pumpFor(tester, 1000);
        expect(banner, findsNothing);
        expect(appState.syncRuns, greaterThan(runs));
      }, server.client);
    });

    testWidgets('closing it is remembered (for a week)', (tester) async {
      await http.runWithClient(() async {
        await boot(tester);
        await tester.tap(find.byKey(const ValueKey('exact-banner-close')));
        await pumpFor(tester, 600);
        expect(banner, findsNothing);
        final at = (await SharedPreferences.getInstance()).getInt(
          'exactBannerDismissedAt',
        );
        expect(at, isNotNull);
        await appState.refreshExactAlarmBanner();
        expect(appState.exactAlarmBanner.value, isFalse);
      }, server.client);
    });

    testWidgets('closed 8 days ago → back', (tester) async {
      final old = DateTime.now().subtract(const Duration(days: 8));
      await http.runWithClient(() async {
        await boot(
          tester,
          prefs: {'exactBannerDismissedAt': old.millisecondsSinceEpoch},
        );
        expect(banner, findsOneWidget);
      }, server.client);
    });

    testWidgets('takes the place of the brand nudge while it is up', (
      tester,
    ) async {
      device.info = const DeviceInfo(manufacturer: 'TECNO', brand: 'TECNO');
      await http.runWithClient(() async {
        await boot(tester);
        expect(banner, findsOneWidget);
        expect(find.byKey(const ValueKey('alarm-nudge')), findsNothing);
        await tester.tap(find.byKey(const ValueKey('exact-banner-close')));
        await pumpFor(tester, 600);
        expect(find.byKey(const ValueKey('alarm-nudge')), findsOneWidget);
      }, server.client);
    });
  });
}

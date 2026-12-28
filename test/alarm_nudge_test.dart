import 'package:app/main.dart';
import 'package:app/services/device_platform.dart';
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
  late FakeServer server;
  late FakeDevice device;

  setUp(() {
    server = FakeServer();
    device = FakeDevice();
    DevicePlatform.instance = device;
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

  final nudge = find.byKey(const ValueKey('alarm-nudge'));

  testWidgets('a Tecno phone with a task gets the card on Today', (
    tester,
  ) async {
    await http.runWithClient(() async {
      await boot(tester);
      expect(nudge, findsOneWidget);
      expect(find.text('Make sure your alarms ring'), findsOneWidget);
    }, server.client);
  });

  testWidgets(
    '"Check now" opens Alarm reliability and the card does not come back',
    (tester) async {
      await http.runWithClient(() async {
        await boot(tester);
        await tester.tap(find.byKey(const ValueKey('alarm-nudge-open')));
        await pumpFor(tester, 1000);
        expect(find.text('Alarms & notifications'), findsOneWidget);
        await tester.pageBack();
        await pumpFor(tester, 800);
        expect(nudge, findsNothing);
        expect(
          (await SharedPreferences.getInstance()).getBool(
            'alarmNudgeDismissed',
          ),
          isTrue,
        );
      }, server.client);
    },
  );

  testWidgets('closing the card is remembered for the next launch', (
    tester,
  ) async {
    await http.runWithClient(() async {
      await boot(tester);
      await tester.tap(find.byKey(const ValueKey('alarm-nudge-close')));
      await pumpFor(tester, 600);
      expect(nudge, findsNothing);
      expect(
        (await SharedPreferences.getInstance()).getBool('alarmNudgeDismissed'),
        isTrue,
      );
      await appState.refreshAlarmNudge();
      expect(appState.alarmNudge.value, isFalse);
    }, server.client);
  });

  for (final (m, b) in const [
    ('samsung', 'samsung'),
    ('Google', 'google'),
    ('Walton', 'Walton'),
  ]) {
    testWidgets('a $m phone is not nudged', (tester) async {
      device.info = DeviceInfo(manufacturer: m, brand: b);
      await http.runWithClient(() async {
        await boot(tester);
        expect(nudge, findsNothing);
      }, server.client);
    });
  }

  testWidgets('nothing to nudge about before the first task', (tester) async {
    await http.runWithClient(() async {
      await boot(tester, withTask: false);
      expect(nudge, findsNothing);
    }, server.client);
  });

  testWidgets('no nudge once an alarm test has worked', (tester) async {
    await http.runWithClient(() async {
      await boot(
        tester,
        prefs: {'alarmTestHistory': '[{"at":1764583200000,"ok":true}]'},
      );
      expect(nudge, findsNothing);
    }, server.client);
  });

  testWidgets('a failed test does not hide the nudge', (tester) async {
    await http.runWithClient(() async {
      await boot(
        tester,
        prefs: {'alarmTestHistory': '[{"at":1764583200000,"ok":false}]'},
      );
      expect(nudge, findsOneWidget);
    }, server.client);
  });

  testWidgets('adding the first task brings the card up', (tester) async {
    await http.runWithClient(() async {
      await boot(tester, withTask: false);
      expect(nudge, findsNothing);
      await appState.addTask(
        title: 'Call mom',
        dueAt: DateTime.now().add(const Duration(hours: 2)),
      );
      await pumpFor(tester, 800);
      expect(nudge, findsOneWidget);
    }, server.client);
  });

  testWidgets('a phone that does not say what it is is not nudged', (
    tester,
  ) async {
    device.info = null;
    await http.runWithClient(() async {
      await boot(tester);
      expect(nudge, findsNothing);
    }, server.client);
  });
}

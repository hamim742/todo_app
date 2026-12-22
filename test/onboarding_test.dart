import 'dart:convert';

import 'package:app/l10n/lang.dart';
import 'package:app/main.dart';
import 'package:app/services/device_platform.dart';
import 'package:app/services/notification_service.dart';
import 'package:app/services/speech_service.dart';
import 'package:app/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'alarm_fakes.dart';
import 'fake_backend.dart';
import 'fake_speech.dart';

Future<void> pumpFor(WidgetTester t, [int ms = 500]) async {
  for (var i = 0; i < ms ~/ 100; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  late FakeServer server;
  late FakeDevice device;
  var asked = 0;
  ({bool? notifications, bool? exactAlarms}) perm = (
    notifications: null,
    exactAlarms: null,
  );
  final originalSpeech = speechServiceFactory;

  Future<void> boot(
    WidgetTester tester, {
    Map<String, Object> prefs = const {},
    bool tour = true,
    Size size = const Size(360, 800),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    appState.resetForTest();
    AppState.onboardingEnabled = tour;
    SharedPreferences.setMockInitialValues(prefs);
    await appState.loadSettings();
    addTearDown(() {
      appState.stopTicker();
      appState.resetForTest();
      tester.view.reset();
    });
    await tester.pumpWidget(const TodoApp());
    appState.start();
    await pumpFor(tester, 2500);
  }

  setUp(() {
    server = FakeServer();
    device = FakeDevice();
    DevicePlatform.instance = device;
    asked = 0;
    perm = (notifications: null, exactAlarms: null);
    NotificationService.instance.permissionStatusOverride = () async => perm;
    NotificationService.instance.requestPermissionsOverride = () async {
      asked++;
      if (perm.notifications == false) {
        perm = (notifications: true, exactAlarms: perm.exactAlarms);
      }
    };
  });

  tearDown(() {
    AppState.onboardingEnabled = false;
    NotificationService.instance.permissionStatusOverride = null;
    NotificationService.instance.requestPermissionsOverride = null;
    speechServiceFactory = originalSpeech;
    appLang.value = AppLang.en;
  });

  Finder key(String k) => find.byKey(ValueKey(k));
  Future<SharedPreferences> prefs() => SharedPreferences.getInstance();

  Future<void> tapKey(WidgetTester t, String k, [int ms = 600]) async {
    await t.ensureVisible(key(k)); // a long step scrolls inside the card
    await t.pump();
    await t.tap(key(k));
    await pumpFor(t, ms);
  }

  testWidgets('a brand-new install opens the tour over Today, on step 1 of 4', (
    tester,
  ) async {
    await http.runWithClient(() async {
      await boot(tester);
      expect(find.text('Welcome to Gochano Life 👋'), findsOneWidget);
      expect(find.text('Step 1 of 4'), findsOneWidget);
      expect(key('ob-back'), findsNothing, reason: 'no Back on the first step');
      expect(find.text('Skip'), findsOneWidget);
      expect(
        asked,
        0,
        reason: 'permissions are asked on the tour\'s own step, not at launch',
      );
      expect(tester.takeException(), isNull);
    }, server.client);
  });

  testWidgets('full flow: language → name → permissions → first task', (
    tester,
  ) async {
    perm = (notifications: false, exactAlarms: false);
    device.battery = false;
    await http.runWithClient(() async {
      await boot(tester);

      // 1 — language applies at once and is remembered
      await tapKey(tester, 'ob-lang-bn');
      expect(find.text('গোছানো লাইফ-এ স্বাগতম 👋'), findsOneWidget);
      expect(find.text('ধাপ ১/৪'), findsOneWidget);
      expect((await prefs()).getString('uiLang'), 'bn');
      await tapKey(tester, 'ob-lang-en');
      expect(find.text('Welcome to Gochano Life 👋'), findsOneWidget);
      await tapKey(tester, 'ob-next');

      // 2 — name: the default "Guest" is not prefilled; it is saved to the account
      expect(find.text('What should we call you?'), findsOneWidget);
      expect(
        tester.widget<TextField>(key('ob-name')).controller!.text,
        isEmpty,
      );
      await tester.enterText(key('ob-name'), '  Rina Akter ');
      await tapKey(tester, 'ob-next', 900);
      expect(server.bodies['PATCH /user/me'], {'name': 'Rina Akter'});
      expect(appState.user?.name, 'Rina Akter');

      // 3 — permissions: nothing asked until the button is pressed
      expect(find.text('Never miss a reminder'), findsOneWidget);
      expect(asked, 0);
      expect(key('ob-notifications'), findsOneWidget);
      expect(key('ob-exact'), findsOneWidget);
      expect(key('ob-battery'), findsOneWidget);
      expect(key('ob-scroll-hint'), findsNothing, reason: 'a tall phone');
      await tapKey(tester, 'ob-notifications-action');
      expect(asked, 1);
      expect(find.text('Notifications are on'), findsOneWidget);
      await tapKey(tester, 'ob-exact-action');
      await tapKey(tester, 'ob-battery-action');
      expect(device.opened, ['exact', 'battery']);
      await tapKey(tester, 'ob-next');

      // 4 — first task, typed
      expect(find.text('Add your first task'), findsOneWidget);
      expect(find.text('Skip, I\'ll do it later'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(find.byKey(const ValueKey('ob-task-add')))
            .onPressed,
        isNull,
        reason: 'nothing typed yet',
      );
      await tester.enterText(key('ob-task-field'), 'Call mom tomorrow at 5 pm');
      await pumpFor(tester, 200);
      await tapKey(tester, 'ob-task-add', 1200);

      final body = server.bodies['POST /tasks']!;
      expect(body['title'], 'Call mom');
      final due = DateTime.parse(body['dueAt'] as String).toLocal();
      final tomorrow = DateTime.now().add(const Duration(days: 1));
      expect(
        [due.year, due.month, due.day, due.hour],
        [tomorrow.year, tomorrow.month, tomorrow.day, 17],
      );

      // the tour is gone for good, we are on Today and greeted by name
      expect(find.text('Step 4 of 4'), findsNothing);
      expect(find.text('Rina'), findsOneWidget);
      final p = await prefs();
      expect(p.getBool(AppState.kOnboardedKey), isTrue);
      expect(appState.onboardingPending, isFalse);
      expect(tester.takeException(), isNull);
    }, server.client);
  });

  testWidgets('the first task can be spoken', (tester) async {
    final fake = FakeSpeech();
    speechServiceFactory = () => fake;
    await http.runWithClient(() async {
      await boot(tester);
      await tapKey(tester, 'ob-next');
      await tapKey(tester, 'ob-next', 900);
      await tapKey(tester, 'ob-next');
      await tapKey(tester, 'ob-speak', 900);
      fake.hear('buy rice tomorrow at 9 am', isFinal: true);
      await pumpFor(tester, 600);
      await tester.tap(find.text('Use this'));
      await pumpFor(tester, 1500);
      expect(server.bodies['POST /tasks']!['title'], 'Buy rice');
      expect((await prefs()).getBool(AppState.kOnboardedKey), isTrue);
      expect(find.text('Step 4 of 4'), findsNothing);
    }, server.client);
  });

  testWidgets('every step can be skipped; the tour never shows again', (
    tester,
  ) async {
    await http.runWithClient(() async {
      await boot(tester);
      await tapKey(tester, 'ob-skip', 900);
      expect(find.text('Step 1 of 4'), findsNothing);
      expect((await prefs()).getBool(AppState.kOnboardedKey), isTrue);
      expect(appState.onboardingPending, isFalse);
      expect(
        asked,
        1,
        reason: 'skipping still asks for notification permission once, as the app always did',
      );
      expect(server.requests, isNot(contains('PATCH /user/me')));
      expect(server.requests, isNot(contains('POST /tasks')));
    }, server.client);
  });

  testWidgets(
    'once finished (flag saved) the next launch goes straight to Today',
    (tester) async {
      await http.runWithClient(() async {
        await boot(tester, prefs: {AppState.kOnboardedKey: true});
        expect(appState.onboardingPending, isFalse);
        expect(find.textContaining('of 4'), findsNothing);
        expect(find.text('Today'), findsWidgets);
        expect(
          asked,
          1,
          reason: 'asks for notifications once at start, as before the tour',
        );
      }, server.client);
    },
  );

  for (final steps in [1, 2, 3]) {
    testWidgets('"Skip" works on step ${steps + 1}', (tester) async {
      await http.runWithClient(() async {
        await boot(tester);
        for (var i = 0; i < steps; i++) {
          await tapKey(tester, 'ob-next', 900);
        }
        expect(find.text('Step ${steps + 1} of 4'), findsOneWidget);
        await tapKey(tester, 'ob-skip', 900);
        expect(find.textContaining('of 4'), findsNothing);
        expect((await prefs()).getBool(AppState.kOnboardedKey), isTrue);
      }, server.client);
    });
  }

  testWidgets('Back returns to the previous step', (tester) async {
    await http.runWithClient(() async {
      await boot(tester);
      await tapKey(tester, 'ob-next');
      await tester.enterText(key('ob-name'), 'Rina');
      await tapKey(tester, 'ob-next', 900); // saved, now on step 3
      expect(find.text('Step 3 of 4'), findsOneWidget);
      await tapKey(tester, 'ob-back');
      expect(find.text('Step 2 of 4'), findsOneWidget);
      await tapKey(tester, 'ob-back');
      expect(find.text('Step 1 of 4'), findsOneWidget);
      expect(key('ob-back'), findsNothing);
    }, server.client);
  });

  testWidgets('the Android back button goes back a step, then skips', (
    tester,
  ) async {
    await http.runWithClient(() async {
      await boot(tester);
      await tapKey(tester, 'ob-next');
      expect(find.text('Step 2 of 4'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await pumpFor(tester, 600);
      expect(find.text('Step 1 of 4'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await pumpFor(tester, 900);
      expect(find.textContaining('of 4'), findsNothing);
      expect((await prefs()).getBool(AppState.kOnboardedKey), isTrue);
    }, server.client);
  });

  testWidgets('a name that cannot be saved does not block the tour', (
    tester,
  ) async {
    server.offline = true;
    await http.runWithClient(() async {
      await boot(
        tester,
        prefs: {
          'token': 't',
          'user': jsonEncode({
            'id': 'u1',
            'name': 'Guest',
            'email': 'g@guest.local',
          }),
        },
      );
      await tapKey(tester, 'ob-next');
      await tester.enterText(key('ob-name'), 'Rina');
      await tapKey(tester, 'ob-next', 1500);
      expect(find.text('Step 3 of 4'), findsOneWidget);
    }, server.client);
  });

  testWidgets('blocked notifications → the step points to the app settings', (
    tester,
  ) async {
    perm = (notifications: false, exactAlarms: null);
    NotificationService.instance.requestPermissionsOverride = () async {
      asked++; // the user said no
    };
    await http.runWithClient(() async {
      await boot(tester);
      await tapKey(tester, 'ob-next');
      await tapKey(tester, 'ob-next', 900);
      expect(
        key('ob-exact'),
        findsNothing,
        reason: 'not reported on this phone',
      );
      await tapKey(tester, 'ob-notifications-action');
      expect(find.textContaining('Notifications are blocked'), findsOneWidget);
      await tapKey(tester, 'ob-notifications-action');
      expect(device.opened, ['notifications']);
    }, server.client);
  });

  testWidgets(
    'an existing install (already asked for notifications) never sees the tour',
    (tester) async {
      await http.runWithClient(() async {
        await boot(tester, prefs: {'notifAsked': true});
        expect(find.textContaining('of 4'), findsNothing);
        expect(appState.onboardingPending, isFalse);
      }, server.client);
    },
  );

  testWidgets('Settings → "Show the welcome tour again" reopens it', (
    tester,
  ) async {
    await http.runWithClient(() async {
      await boot(tester, prefs: {AppState.kOnboardedKey: true});
      expect(find.textContaining('of 4'), findsNothing);
      await tester.tap(find.text('Settings').last);
      await pumpFor(tester, 1200);
      await tester.scrollUntilVisible(
        key('tour-row'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await pumpFor(tester, 300);
      await tester.tap(find.text('Show the welcome tour again'));
      await pumpFor(tester, 900);
      expect(find.text('Step 1 of 4'), findsOneWidget);
      await tapKey(tester, 'ob-skip', 900);
      expect(find.textContaining('of 4'), findsNothing);
    }, server.client);
  });

  for (final dark in [false, true]) {
    for (final bn in [false, true]) {
      testWidgets(
        'every step fits a 320dp phone (${dark ? 'dark' : 'light'}, ${bn ? 'Bangla' : 'English'})',
        (tester) async {
          perm = (notifications: false, exactAlarms: false);
          device.battery = false;
          await http.runWithClient(() async {
            await boot(
              tester,
              size: const Size(320, 640),
              prefs: {
                'themeMode': dark ? 'dark' : 'light',
                'uiLang': bn ? 'bn' : 'en',
              },
            );
            for (var i = 0; i < 3; i++) {
              expect(tester.takeException(), isNull, reason: 'step ${i + 1}');
              if (i == 2) {
                // permissions on a small phone: the hint that more cards are below, and the battery
                // instruction with both names of the setting
                expect(key('ob-scroll-hint'), findsOneWidget);
                final battery = bn
                    ? ['Unrestricted / সীমাহীন', 'অপটিমাইজ করবেন না']
                    : ['“Unrestricted”', '“Don’t optimise”'];
                for (final t in battery) {
                  expect(find.textContaining(t), findsOneWidget, reason: t);
                }
              }
              await tapKey(tester, 'ob-next', 900);
            }
            expect(tester.takeException(), isNull, reason: 'step 4');
          }, server.client);
        },
      );
    }
  }

  testWidgets('Bangla by default on a fresh install', (tester) async {
    defaultAppLang = AppLang.bn;
    addTearDown(() => defaultAppLang = AppLang.en);
    await http.runWithClient(() async {
      await boot(tester);
      expect(find.text('গোছানো লাইফ-এ স্বাগতম 👋'), findsOneWidget);
      expect(find.text('এড়িয়ে যান'), findsOneWidget);
    }, server.client);
  });
}

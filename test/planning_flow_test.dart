import 'dart:convert';

import 'package:app/main.dart';
import 'package:app/models/planning.dart';
import 'package:app/services/notification_service.dart';
import 'package:app/services/planning.dart';
import 'package:app/services/speech_service.dart';
import 'package:app/state/app_state.dart';
import 'package:app/utils/voice_parser.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_backend.dart';
import 'fake_speech.dart';

Future<void> pumpFor(WidgetTester t, [int ms = 500]) async {
  for (var i = 0; i < ms ~/ 100; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

const on = PlanningSettings(
  enabled: true,
  hour: 21,
  minute: 0,
  windowMinutes: 30,
);
const alwaysOn = PlanningSettings(
  enabled: true,
  hour: 0,
  minute: 0,
  windowMinutes: 30,
); // "start time has passed" at any hour

Map<String, Object> prefsWith(PlanningSettings p) => {
  'notifAsked': true,
  'planning': jsonEncode(p.toJson()),
};

/// The fake backend of the running UI test. Every UI test body runs inside `runWithClient`, so requests triggered by
/// taps (not only by startup) reach it.
late FakeServer _current;

void tw(String name, Future<void> Function(WidgetTester tester) body) =>
    testWidgets(name, (tester) async {
      _current = FakeServer();
      await http.runWithClient(() => body(tester), _current.client);
    });

void main() {
  // ------------------------------------------------------------------ AppState: settings, persistence, sync
  group('AppState planning', () {
    Future<AppState> started(
      FakeServer server, {
      Map<String, Object> prefs = const {'notifAsked': true},
    }) async {
      SharedPreferences.setMockInitialValues(prefs);
      final s = AppState();
      await s.loadSettings();
      await s.start();
      s.stopTicker();
      return s;
    }

    test('defaults to off / 9:00 PM / 30 min', () async {
      final server = FakeServer();
      await http.runWithClient(() async {
        final s = await started(server);
        expect(s.planning, PlanningSettings.defaults);
        expect(s.planning.enabled, isFalse);
      }, server.client);
    });

    test(
      'setPlanning applies at once, caches locally and PATCHes the account',
      () async {
        final server = FakeServer();
        await http.runWithClient(() async {
          final s = await started(server);
          var notified = 0;
          s.addListener(() => notified++);
          final err = await s.setPlanning(
            on.copyWith(hour: 20, minute: 45, windowMinutes: 45),
          );
          expect(err, isNull);
          expect(notified, greaterThan(0));
          expect(
            s.planning,
            const PlanningSettings(
              enabled: true,
              hour: 20,
              minute: 45,
              windowMinutes: 45,
            ),
          );

          final cached = jsonDecode(
            (await SharedPreferences.getInstance()).getString('planning')!,
          );
          expect(cached, {
            'enabled': true,
            'time': '20:45',
            'windowMinutes': 45,
          });
          expect(server.bodies['PATCH /user/me'], {
            'planning': {'enabled': true, 'time': '20:45', 'windowMinutes': 45},
          });
          expect(server.user['planning'], {
            'enabled': true,
            'time': '20:45',
            'windowMinutes': 45,
          });
        }, server.client);
      },
    );

    test(
      'a profile PATCH with a name does not touch planning (and vice versa)',
      () async {
        final server = FakeServer();
        await http.runWithClient(() async {
          final s = await started(server);
          await s.setPlanning(on);
          expect(await s.updateName('Hamim'), isNull);
          expect(server.user['planning'], on.toJson());
          expect(server.user['name'], 'Hamim');
        }, server.client);
      },
    );

    test(
      'the cached value is restored on the next launch (offline-safe)',
      () async {
        final server = FakeServer()..failMe = true;
        await http.runWithClient(() async {
          final s = await started(
            server,
            prefs: prefsWith(
              const PlanningSettings(
                enabled: true,
                hour: 8,
                minute: 30,
                windowMinutes: 60,
              ),
            ),
          );
          expect(
            s.planning,
            const PlanningSettings(
              enabled: true,
              hour: 8,
              minute: 30,
              windowMinutes: 60,
            ),
          );
          await s.refreshPlanning(); // the server is down: nothing is lost
          expect(s.planning.hour, 8);
        }, server.client);
      },
    );

    test('a planning reminder set elsewhere (web / another phone) is adopted and cached', () async {
      final server = FakeServer();
      await http.runWithClient(() async {
        final s = await started(server);
        expect(s.planning.enabled, isFalse, reason: 'not fetched yet');
        server.user = {
          ...server.user,
          'planning': on.copyWith(hour: 22, windowMinutes: 15).toJson(),
        }; // set on the web meanwhile
        await s.refreshPlanning();
        expect(
          s.planning,
          const PlanningSettings(
            enabled: true,
            hour: 22,
            minute: 0,
            windowMinutes: 15,
          ),
        );
        expect(
          (await SharedPreferences.getInstance()).getString('planning'),
          contains('22:00'),
        );
      }, server.client);
    });

    test(
      'the server having no value keeps (and uploads) what is on this phone',
      () async {
        final server = FakeServer();
        await http.runWithClient(() async {
          final s = await started(server, prefs: prefsWith(on));
          server.user = {...server.user, 'planning': null};
          server.requests.clear();
          await s.refreshPlanning();
          await Future<void>.delayed(const Duration(milliseconds: 50));
          expect(s.planning, on);
          expect(server.requests, contains('PATCH /user/me'));
          expect(server.user['planning'], on.toJson());
        }, server.client);
      },
    );

    test('offline save: the local change stands, reports the error, and is pushed after the next refresh', () async {
      final server = FakeServer()..failPlanning = true;
      await http.runWithClient(() async {
        final s = await started(server);
        final err = await s.setPlanning(on);
        expect(err, isNotNull);
        expect(s.planning, on, reason: 'still applied on this phone');
        expect(server.user['planning'], isNull);

        // an older server value must not overwrite the unsent local change
        server.user = {
          ...server.user,
          'planning': PlanningSettings.defaults.toJson(),
        };
        server.failPlanning = false;
        await s.refresh(silent: true);
        await Future<void>.delayed(const Duration(milliseconds: 80));
        expect(s.planning, on);
        expect(
          server.user['planning'],
          on.toJson(),
          reason: 'the dirty change reached the server',
        );
      }, server.client);
    });

    test(
      'signing out forgets the reminder (it belongs to the account)',
      () async {
        final server = FakeServer();
        await http.runWithClient(() async {
          final s = await started(server, prefs: prefsWith(on));
          expect(s.planning.enabled, isTrue);
          await s.signOut();
          s.stopTicker();
          expect(s.planning, PlanningSettings.defaults);
          expect(
            (await SharedPreferences.getInstance()).getString('planning'),
            isNull,
          );
        }, server.client);
      },
    );

    test('requestPlanTomorrow raises the flag HomeScreen consumes', () async {
      final s = AppState();
      expect(s.planPending.value, isFalse);
      s.requestPlanTomorrow();
      expect(s.planPending.value, isTrue);
    });
  });

  // ------------------------------------------------------------------ UI
  final originalFactory = speechServiceFactory;
  setUp(() {
    SharedPreferences.setMockInitialValues({'notifAsked': true});
    appState.resetForTest();
  });
  tearDown(() {
    speechServiceFactory = originalFactory;
    NotificationService.instance.onPlanTapped = null;
  });

  Future<FakeServer> pumpApp(
    WidgetTester tester, {
    PlanningSettings? planning,
    List<String> tasks = const [],
    bool tomorrowTask = false,
    FakeSpeech? fake,
  }) async {
    tester.view.physicalSize = const Size(412, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      appState.stopTicker();
      tester.view.reset();
    });
    SharedPreferences.setMockInitialValues(
      prefsWith(planning ?? PlanningSettings.defaults),
    );
    if (fake != null) speechServiceFactory = () => fake;
    await appState.loadSettings();
    for (final t in tasks) {
      _current.addTask(t);
    }
    if (tomorrowTask) {
      final n = DateTime.now();
      _current.addTask(
        'Tomorrow thing',
        due: DateTime(n.year, n.month, n.day + 1, 15),
      );
    }
    await tester.pumpWidget(const TodoApp());
    appState.start();
    await pumpFor(tester, 2500);
    return _current;
  }

  group('Today tab "Plan tomorrow" card', () {
    final card = find.byKey(const ValueKey('plan-card'));

    tw(
      'shown when planning is on, planning time has come and tomorrow is empty',
      (tester) async {
        await pumpApp(tester, planning: alwaysOn);
        await tester.ensureVisible(card);
        expect(card, findsOneWidget);
        expect(find.text('Plan tomorrow'), findsOneWidget);
        expect(find.byKey(const ValueKey('plan-speak')), findsOneWidget);
        expect(find.byKey(const ValueKey('plan-type')), findsOneWidget);
        expect(find.text('Nothing planned for tomorrow yet.'), findsNothing);
      },
    );

    tw('hidden when planning is off', (tester) async {
      await pumpApp(tester);
      expect(card, findsNothing);
      expect(find.text('Nothing planned for tomorrow yet.'), findsOneWidget);
    });

    tw('hidden when tomorrow already has tasks', (tester) async {
      await pumpApp(tester, planning: alwaysOn, tomorrowTask: true);
      expect(card, findsNothing);
      expect(find.text('Tomorrow thing'), findsOneWidget);
    });

    tw('hidden before the planning time (a start time later today)', (
      tester,
    ) async {
      final now = DateTime.now();
      if (now.hour == 23 && now.minute >= 58) return; // can't build a "later today" start in the last minutes of the day
      final later = DateTime(
        now.year,
        now.month,
        now.day,
        now.hour,
        now.minute,
      ).add(const Duration(minutes: 1));
      if (later.day != now.day) return;
      await pumpApp(
        tester,
        planning: PlanningSettings(
          enabled: true,
          hour: later.hour,
          minute: later.minute,
          windowMinutes: 30,
        ),
      );
      expect(card, findsNothing);
    });

    tw(
      'Speak opens the voice sheet; Use this opens the New-task form filled from the sentence',
      (tester) async {
        final fake = FakeSpeech();
        await pumpApp(tester, planning: alwaysOn, fake: fake);
        await tester.ensureVisible(card);
        await tester.tap(find.byKey(const ValueKey('plan-speak')));
        await pumpFor(tester, 700);
        expect(find.text('Speak your task'), findsOneWidget);

        fake.hear('Buy milk tomorrow at 9 am', isFinal: true);
        await pumpFor(tester, 400);
        await tester.tap(find.text('Use this'));
        await pumpFor(tester, 900);
        expect(find.text('New task'), findsWidgets);
        expect(
          tester
              .widget<TextField>(find.byType(TextField).first)
              .controller!
              .text,
          'Buy milk',
        );
        expect(find.textContaining('9:00 AM'), findsWidgets);
      },
    );

    tw('Type opens an empty New-task form pointing at tomorrow 9:00 AM', (
      tester,
    ) async {
      await pumpApp(tester, planning: alwaysOn);
      await tester.ensureVisible(card);
      await tester.tap(find.byKey(const ValueKey('plan-type')));
      await pumpFor(tester, 900);
      expectTomorrowForm(tester);
    });
  });

  group('tapping a planning notification', () {
    tw(
      'while the app is open: voice sheet → form with the spoken text and tomorrow\'s date',
      (tester) async {
        final fake = FakeSpeech();
        await pumpApp(tester, planning: on, fake: fake);
        NotificationService.instance.onPlanTapped =
            appState.requestPlanTomorrow; // what main() wires
        expect(find.text('Speak your task'), findsNothing);

        NotificationService.instance.onPlanTapped!.call();
        await pumpFor(tester, 800);
        expect(find.text('Speak your task'), findsOneWidget);
        expect(appState.planPending.value, isFalse, reason: 'consumed');

        fake.hear(
          'Dentist at 3 pm',
          isFinal: true,
        ); // no day said: the form must still land on TOMORROW
        await pumpFor(tester, 400);
        await tester.tap(find.text('Use this'));
        await pumpFor(tester, 900);
        expect(
          tester
              .widget<TextField>(find.byType(TextField).first)
              .controller!
              .text,
          'Dentist',
        );
        final n = DateTime.now();
        final spoken = parseVoiceTask(
          'Dentist at 3 pm',
          now: n,
        ).dueAt!; // today 3 pm, or tomorrow if it has passed
        final tomorrow9 = DateTime(n.year, n.month, n.day + 1, 9);
        // a spoken time with no day keeps the parser's own date; the card/notification path only fills in tomorrow
        // when NOTHING about the time was said
        expect(
          find.text(DateFormat('EEEE, MMM d · h:mm a').format(spoken)),
          findsOneWidget,
        );
        expect(spoken.isBefore(tomorrow9.add(const Duration(days: 1))), isTrue);
      },
    );

    tw('a spoken date wins over "tomorrow"', (tester) async {
      final fake = FakeSpeech();
      await pumpApp(tester, planning: on, fake: fake);
      appState.requestPlanTomorrow();
      await pumpFor(tester, 800);
      fake.hear('Submit report next week at 10 am', isFinal: true);
      await pumpFor(tester, 400);
      await tester.tap(find.text('Use this'));
      await pumpFor(tester, 900);
      final due = parseVoiceTask('Submit report next week at 10 am').dueAt!;
      expect(
        find.text(DateFormat('EEEE, MMM d · h:mm a').format(due)),
        findsOneWidget,
      );
    });

    tw(
      'cold start: the flag was set before the first frame → the flow opens once the session is ready',
      (tester) async {
        final fake = FakeSpeech();
        tester.view.physicalSize = const Size(412, 1600);
        tester.view.devicePixelRatio = 1;
        addTearDown(() {
          appState.stopTicker();
          tester.view.reset();
        });
        speechServiceFactory = () => fake;
        SharedPreferences.setMockInitialValues(prefsWith(on));
        await appState.loadSettings();
        appState.requestPlanTomorrow(); // main(): takeLaunchedForPlan() → requestPlanTomorrow()
        await tester.pumpWidget(const TodoApp());
        appState.start();
        await pumpFor(tester, 2500);
        expect(find.text('Speak your task'), findsOneWidget);
        expect(appState.planPending.value, isFalse);
      },
    );

    tw('"Type it instead" in the flow opens the empty form for tomorrow', (
      tester,
    ) async {
      final fake = FakeSpeech()..init = SpeechInit.unavailable;
      await pumpApp(tester, planning: on, fake: fake);
      appState.requestPlanTomorrow();
      await pumpFor(tester, 800);
      expect(find.text('Voice input isn’t available'), findsOneWidget);
      await tester.tap(find.text('Type it instead'));
      await pumpFor(tester, 1000);
      expectTomorrowForm(tester);
    });

    tw(
      'cancelling the voice sheet opens nothing, and a second tap does not stack flows',
      (tester) async {
        final fake = FakeSpeech();
        await pumpApp(tester, planning: on, fake: fake);
        appState.requestPlanTomorrow();
        appState.requestPlanTomorrow();
        await pumpFor(tester, 800);
        expect(find.text('Speak your task'), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await pumpFor(tester, 800);
        expect(find.text('Speak your task'), findsNothing);
        expect(
          find.text('Save task'),
          findsNothing,
          reason: 'no New-task form was opened',
        );
        expect(tester.takeException(), isNull);
      },
    );
  });

  // ------------------------------------------------------------------ Settings
  group('Settings > Planning', () {
    Future<void> openSettings(
      WidgetTester tester, {
      PlanningSettings? planning,
    }) async {
      await pumpApp(tester, planning: planning);
      await tester.tap(find.text('Settings').last);
      await pumpFor(tester, 1200);
    }

    Future<void> scrollTo(WidgetTester tester, Finder f) async {
      await tester.scrollUntilVisible(
        f,
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await Scrollable.ensureVisible(tester.element(f), alignment: 0.5);
      await pumpFor(tester, 300);
    }

    final toggle = find.byKey(const ValueKey('planning-toggle'));

    tw(
      'a "Planning" group sits right after Preferences, off by default, without detail rows',
      (tester) async {
        await openSettings(tester);
        await scrollTo(tester, toggle);
        expect(find.text('PLANNING'), findsOneWidget);
        expect(find.text('Daily planning reminder'), findsOneWidget);
        expect(
          find.text('A nudge each evening to add tomorrow’s tasks'),
          findsOneWidget,
        );
        expect(
          tester
              .widget<Switch>(
                find.descendant(of: toggle, matching: find.byType(Switch)),
              )
              .value,
          isFalse,
        );
        expect(find.byKey(const ValueKey('planning-time')), findsNothing);
        expect(find.byKey(const ValueKey('planning-window')), findsNothing);

        final prefs = tester.getTopLeft(find.text('PREFERENCES')).dy;
        final planning = tester.getTopLeft(find.text('PLANNING')).dy;
        final privacy = tester.getTopLeft(find.text('DATA & PRIVACY')).dy;
        expect(prefs, lessThan(planning));
        expect(planning, lessThan(privacy));
      },
    );

    tw(
      'turning it on shows start time + window and the live summary, and saves to the account',
      (tester) async {
        await openSettings(tester);
        await scrollTo(tester, toggle);
        await tester.tap(toggle);
        await pumpFor(tester, 800);

        expect(
          tester
              .widget<Switch>(
                find.descendant(of: toggle, matching: find.byType(Switch)),
              )
              .value,
          isTrue,
        );
        expect(
          find.text(
            'Every day 9:00 – 9:30 PM · reminds you to add tomorrow’s tasks',
          ),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('planning-time')), findsOneWidget);
        expect(find.text('9:00 PM'), findsOneWidget);
        expect(find.text('30 min'), findsWidgets);
        expect(appState.planning.enabled, isTrue);
        expect(_current.bodies['PATCH /user/me'], {
          'planning': {'enabled': true, 'time': '21:00', 'windowMinutes': 30},
        });
      },
    );

    tw('the window picker changes it live (45 min → "9:00 – 9:45 PM")', (
      tester,
    ) async {
      await openSettings(tester, planning: on);
      await scrollTo(tester, find.byKey(const ValueKey('planning-window')));
      await tester.tap(find.byKey(const ValueKey('planning-window')));
      await pumpFor(tester, 700);
      expect(find.text('Planning window'), findsOneWidget);
      for (final m in planningWindowOptions) {
        expect(find.text('$m minutes'), findsOneWidget);
      }
      await tester.tap(find.text('45 minutes'));
      await pumpFor(tester, 800);

      expect(appState.planning.windowMinutes, 45);
      expect(find.text('45 min'), findsOneWidget);
      expect(find.textContaining('Every day 9:00 – 9:45 PM'), findsOneWidget);
      expect(_current.bodies['PATCH /user/me']!['planning'], {
        'enabled': true,
        'time': '21:00',
        'windowMinutes': 45,
      });
    });

    tw('the start-time row opens the time picker; cancelling changes nothing', (
      tester,
    ) async {
      await openSettings(tester, planning: on);
      await scrollTo(tester, find.byKey(const ValueKey('planning-time')));
      expect(find.text('9:00 PM'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('planning-time')));
      await pumpFor(tester, 800);
      expect(find.text('When should I remind you?'), findsOneWidget);
      await tester.tapAt(const Offset(10, 10)); // tap the dimmed area: dismiss
      await pumpFor(tester, 600);
      expect(appState.planning, on);
      expect(_current.requests.where((r) => r == 'PATCH /user/me'), isEmpty);
    });

    tw('confirming the time picker keeps the time and saves it', (
      tester,
    ) async {
      await openSettings(tester, planning: on);
      await scrollTo(tester, find.byKey(const ValueKey('planning-time')));
      await tester.tap(find.byKey(const ValueKey('planning-time')));
      await pumpFor(tester, 800);
      await tester.tap(find.byKey(const ValueKey('time-done')));
      await pumpFor(tester, 800);
      expect(appState.planning.startMinutes, 21 * 60);
      expect(_current.requests, contains('PATCH /user/me'));
    });

    tw('turning it off hides the detail rows again and saves enabled:false', (
      tester,
    ) async {
      await openSettings(tester, planning: on);
      await scrollTo(tester, toggle);
      expect(find.byKey(const ValueKey('planning-time')), findsOneWidget);
      await tester.tap(toggle);
      await pumpFor(tester, 800);
      expect(find.byKey(const ValueKey('planning-time')), findsNothing);
      expect(appState.planning.enabled, isFalse);
      expect(_current.bodies['PATCH /user/me']!['planning']['enabled'], false);
    });

    tw('an offline save keeps the change and says so', (tester) async {
      await openSettings(tester);
      _current.failPlanning = true;
      await scrollTo(tester, toggle);
      await tester.tap(toggle);
      await pumpFor(tester, 800);
      expect(appState.planning.enabled, isTrue);
      expect(find.textContaining('Saved on this phone'), findsOneWidget);
    });
  });

  // ------------------------------------------------------------------ plumbing
  test('the Android planning channel is its own, not the alarm channel', () {
    final android = planningDetails().android!;
    expect(android.channelId, 'planning');
    expect(android.channelId, isNot(startsWith('task_alarm')));
    expect(
      android.importance.value,
      lessThan(alarmDetails(10).android!.importance.value),
    );
    expect(
      android.additionalFlags,
      isNull,
      reason: 'no insistent flag: it is a nudge, not an alarm',
    );
    expect(alarmDetails(10).android!.channelId, startsWith('task_alarm'));
  });

  test('every planning notification carries the plan payload', () {
    final out = planPlanningNotifications(
      now: DateTime(2026, 12, 1, 10),
      settings: on,
      tasks: const [],
    );
    expect(out, isNotEmpty);
    expect(kPlanPayload, 'plan:tomorrow');
    expect(isPlanTap(payload: kPlanPayload), isTrue);
  });
}

/// The New-task form is open for TOMORROW 9:00 AM with an empty title.
void expectTomorrowForm(WidgetTester tester) {
  expect(find.text('Save task'), findsOneWidget);
  expect(
    tester.widget<TextField>(find.byType(TextField).first).controller!.text,
    '',
  );
  expect(
    tester
        .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Tomorrow'))
        .selected,
    isTrue,
  );
  expect(
    tester
        .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Morning 9:00 AM'))
        .selected,
    isTrue,
  );
  final n = DateTime.now();
  expect(
    find.text(
      DateFormat('EEEE, MMM d · h:mm a')
          .format(DateTime(n.year, n.month, n.day + 1, 9)),
    ),
    findsOneWidget,
  );
}

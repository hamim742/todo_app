import 'dart:convert';

import 'package:app/l10n/lang.dart';
import 'package:app/main.dart';
import 'package:app/services/analytics.dart';
import 'package:app/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_backend.dart';

class Sent {
  Sent(this.url, this.body);
  final Uri url;
  final Map<String, dynamic> body;
}

void main() {
  final a = Analytics.instance;
  late List<Sent> sent;
  var status = 202;
  var offline = false;

  Future<void> boot([Map<String, Object> prefs = const {}]) async {
    SharedPreferences.setMockInitialValues(prefs);
    a.resetForTest();
    sent = [];
    status = 202;
    offline = false;
    a.versionOverride = '1.0.0';
    a.platformOverride = 'android';
    a.sender = (url, body) async {
      if (offline) return 0;
      sent.add(Sent(url, jsonDecode(body) as Map<String, dynamic>));
      return status;
    };
    await a.init();
  }

  tearDown(a.resetForTest);

  test('is off by default: nothing is sent, nothing is stored', () async {
    await boot();
    expect(a.optedIn, isFalse);
    a.track(AnalyticsEvent.appOpen);
    a.track(AnalyticsEvent.taskCreated);
    await a.flush();
    expect(sent, isEmpty);
    expect(a.queued, 0);
    final p = await SharedPreferences.getInstance();
    expect(p.getKeys().where((k) => k.startsWith('analytics')), isEmpty);
  });

  test('opting in creates a random install id; the payload has exactly the allowed shape', () async {
    await boot();
    appLang.value = AppLang.bn;
    await a.setOptIn(true);
    final id = (await SharedPreferences.getInstance()).getString(
      Analytics.kInstallIdKey,
    )!;
    expect(RegExp(r'^[A-Za-z0-9-]{16,64}$').hasMatch(id), isTrue);

    a.track(AnalyticsEvent.appOpen);
    a.track(AnalyticsEvent.taskCreatedVoice);
    await a.flush();

    expect(sent, hasLength(1));
    expect(sent.single.url.path, endsWith('/events'));
    expect(sent.single.body, {
      'installId': id,
      'platform': 'android',
      'lang': 'bn',
      'version': '1.0.0',
      'events': [
        {'name': 'app_open'},
        {'name': 'task_created_voice'},
      ],
    });
    expect(a.queued, 0);
    appLang.value = AppLang.en;
  });

  test('only the allowed event names exist', () {
    expect(AnalyticsEvent.values.map((e) => e.wire).toSet(), {
      'app_open',
      'onboarding_done',
      'onboarding_skipped',
      'task_created',
      'task_created_voice',
      'task_completed',
      'goal_created',
      'reminder_test_ok',
      'reminder_test_failed',
      'signed_up',
      'language_changed',
    });
  });

  test('app_open counts once per cold start', () async {
    await boot();
    await a.setOptIn(true);
    a.track(AnalyticsEvent.appOpen);
    a.track(AnalyticsEvent.appOpen);
    await a.flush();
    expect(sent.single.body['events'], hasLength(1));
  });

  test(
    'opting out deletes the install id, the queue and the saved choice',
    () async {
      await boot();
      await a.setOptIn(true);
      a.track(AnalyticsEvent.taskCreated);
      expect(a.queued, 1);
      await a.setOptIn(false);
      expect(a.optedIn, isFalse);
      expect(a.queued, 0);
      final p = await SharedPreferences.getInstance();
      expect(p.getString(Analytics.kInstallIdKey), isNull);
      expect(p.getString(Analytics.kQueueKey), isNull);
      expect(p.getBool(Analytics.kOptInKey), isNull);
      a.track(AnalyticsEvent.taskCreated);
      await a.flush();
      expect(sent, isEmpty, reason: 'nothing leaves after opting out');
    },
  );

  test('events wait on the phone while offline (also across a restart) and go out later', () async {
    await boot();
    await a.setOptIn(true);
    offline = true;
    a.track(AnalyticsEvent.taskCreated);
    a.track(AnalyticsEvent.taskCompleted);
    await a.flush();
    expect(sent, isEmpty);
    expect(a.queued, 2);

    // the app is restarted: the saved queue is read again
    final p = await SharedPreferences.getInstance();
    a.resetForTest();
    a.sender = (url, body) async {
      sent.add(Sent(url, jsonDecode(body) as Map<String, dynamic>));
      return 202;
    };
    a.platformOverride = 'android';
    a.versionOverride = '1.0.0';
    await a.init(p);
    expect(a.optedIn, isTrue);
    expect(a.queued, 2);
    await a.flush();
    expect(sent.single.body['events'], [
      {'name': 'task_created'},
      {'name': 'task_completed'},
    ]);
    expect(a.queued, 0);
  });

  test(
    'a server error keeps the events, a refusal (4xx) drops that batch',
    () async {
      await boot();
      await a.setOptIn(true);
      status = 503;
      a.track(AnalyticsEvent.goalCreated);
      await a.flush();
      expect(a.queued, 1);
      status = 400;
      await a.flush();
      expect(a.queued, 0, reason: 'a 400 would never succeed on retry');
    },
  );

  test(
    'the offline queue is capped at 200 and sent in batches of at most 20',
    () async {
      await boot();
      await a.setOptIn(true);
      offline = true;
      for (var i = 0; i < 250; i++) {
        a.track(AnalyticsEvent.taskCompleted);
      }
      expect(a.queued, Analytics.maxQueue);
      offline = false;
      await a.flush();
      expect(sent, hasLength(10));
      expect(
        sent.every((s) => (s.body['events'] as List).length <= 20),
        isTrue,
      );
      expect(a.queued, 0);
    },
  );

  test('the real request carries no auth header and no cookies', () async {
    SharedPreferences.setMockInitialValues({});
    a.resetForTest();
    http.BaseRequest? seen;
    String? body;
    await http.runWithClient(
      () async {
        await a.init();
        a.versionOverride = '1.0.0';
        await a.setOptIn(true);
        a.track(AnalyticsEvent.signedUp);
        await a.flush();
      },
      () => MockClient((req) async {
        seen = req;
        body = req.body;
        return http.Response('{}', 202);
      }),
    );
    expect(seen, isNotNull);
    expect(
      seen!.headers.keys.map((k) => k.toLowerCase()),
      isNot(contains('authorization')),
    );
    expect(
      seen!.headers.keys.map((k) => k.toLowerCase()),
      isNot(contains('cookie')),
    );
    expect(jsonDecode(body!)['events'], [
      {'name': 'signed_up'},
    ]);
  });

  test('analytics never throws into the app', () async {
    // used before init, with a broken sender, and with a sender that throws
    a.resetForTest();
    a.track(AnalyticsEvent.appOpen);
    await a.flush();
    await boot();
    await a.setOptIn(true);
    a.sender = (_, _) async => throw StateError('boom');
    a.track(AnalyticsEvent.taskCreated);
    await a.flush();
    expect(a.queued, 1, reason: 'kept for a later try');
  });

  group('in the app', () {
    late FakeServer server;
    setUp(() => server = FakeServer());

    Future<void> settle(WidgetTester t, [int ms = 1500]) async {
      for (var i = 0; i < ms ~/ 100; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    testWidgets(
      'Settings: switch is off by default, turning it on and off works and is remembered',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1;
        appState.resetForTest();
        addTearDown(() {
          appState.stopTicker();
          appState.resetForTest();
          tester.view.reset();
        });
        SharedPreferences.setMockInitialValues({'notifAsked': true});
        await http.runWithClient(() async {
          await tester.pumpWidget(const TodoApp());
          appState.start();
          await settle(tester, 2500);
          await tester.tap(find.text('Settings').last);
          await settle(tester, 1200);
          final row = find.byKey(const ValueKey('analytics-row'));
          await tester.scrollUntilVisible(
            row,
            200,
            scrollable: find.byType(Scrollable).last,
          );
          await settle(tester, 300);
          expect(find.text('Help improve Shomoymoto'), findsOneWidget);
          expect(
            tester
                .widget<Switch>(find.byKey(const ValueKey('analytics-switch')))
                .value,
            isFalse,
          );
          expect(a.optedIn, isFalse);

          await tester.tap(find.byKey(const ValueKey('analytics-switch')));
          await settle(tester, 400);
          expect(a.optedIn, isTrue);
          expect(
            tester
                .widget<Switch>(find.byKey(const ValueKey('analytics-switch')))
                .value,
            isTrue,
          );
          expect(
            (await SharedPreferences.getInstance()).getBool(
              Analytics.kOptInKey,
            ),
            isTrue,
          );

          await tester.tap(find.byKey(const ValueKey('analytics-switch')));
          await settle(tester, 400);
          expect(a.optedIn, isFalse);
          expect(
            (await SharedPreferences.getInstance()).getString(
              Analytics.kInstallIdKey,
            ),
            isNull,
          );
          expect(tester.takeException(), isNull);
        }, server.client);
      },
    );

    testWidgets(
      'the tour asks gently on its last step, switched off, and skipping leaves it off',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1;
        appState.resetForTest();
        AppState.onboardingEnabled = true;
        SharedPreferences.setMockInitialValues({});
        await appState.loadSettings();
        addTearDown(() {
          AppState.onboardingEnabled = false;
          appState.stopTicker();
          appState.resetForTest();
          tester.view.reset();
        });
        await http.runWithClient(() async {
          await tester.pumpWidget(const TodoApp());
          appState.start();
          await settle(tester, 2500);
          for (var i = 0; i < 3; i++) {
            final next = find.byKey(const ValueKey('ob-next'));
            await tester.ensureVisible(next);
            await tester.tap(next);
            await settle(tester, 700);
          }
          final sw = find.byKey(const ValueKey('ob-analytics-switch'));
          expect(sw, findsOneWidget);
          expect(
            tester.widget<Switch>(sw).value,
            isFalse,
            reason: 'never pre-ticked',
          );
          expect(a.optedIn, isFalse);

          await tester.tap(find.byKey(const ValueKey('ob-skip')));
          await settle(tester, 800);
          expect(a.optedIn, isFalse, reason: 'skipping does not opt in');
          expect(a.asked, isTrue);
          expect(tester.takeException(), isNull);
        }, server.client);
      },
    );

    testWidgets('app events are queued only after opt-in', (tester) async {
      tester.view.physicalSize = const Size(412, 1200);
      tester.view.devicePixelRatio = 1;
      appState.resetForTest();
      addTearDown(() {
        appState.stopTicker();
        appState.resetForTest();
        tester.view.reset();
      });
      SharedPreferences.setMockInitialValues({
        'notifAsked': true,
        Analytics.kOptInKey: true,
      });
      await http.runWithClient(() async {
        await tester.pumpWidget(const TodoApp());
        appState.start();
        await settle(tester, 2500);
        expect(a.optedIn, isTrue);
        expect(
          a.queued,
          greaterThanOrEqualTo(1),
          reason: 'app_open was recorded',
        );
        expect(tester.takeException(), isNull);
        a.resetForTest(); // drop the timer
      }, server.client);
    });
  });
}

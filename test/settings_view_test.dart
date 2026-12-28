import 'package:app/main.dart';
import 'package:app/services/app_links.dart' as links;
import 'package:app/services/firebase_google.dart';
import 'package:flutter/services.dart';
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

Future<void> openSettings(WidgetTester tester) async {
  await tester.pumpWidget(const TodoApp());
  appState.start();
  await settle(tester, 2500);
  await tester.tap(find.text('Settings').last);
  await settle(tester, 1200);
}

Future<void> scrollTo(WidgetTester tester, Finder f) async {
  await tester.scrollUntilVisible(
    f,
    200,
    scrollable: find.byType(Scrollable).last,
  );
  // "visible" can mean "peeking under the app bar": centre it so it can really be tapped
  await Scrollable.ensureVisible(
    tester.element(f),
    alignment: 0.5,
  ); // zero duration: jumps, no frames to wait for
  await settle(tester, 300);
}

void main() {
  void setup(WidgetTester tester, {Map<String, Object> prefs = const {}}) {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    appState.resetForTest();
    links.shareExport = (json, now) async =>
        false; // no share sheet in tests → clipboard fallback
    addTearDown(() {
      appState.resetForTest();
      links.shareExport = links.shareExportFile;
      tester.view.reset();
    });
    SharedPreferences.setMockInitialValues({'notifAsked': true, ...prefs});
  }

  for (final mode in ['light', 'dark']) {
    testWidgets('settings renders every group and row at 360dp ($mode)', (
      tester,
    ) async {
      setup(tester, prefs: {'themeMode': mode});
      final server = FakeServer();
      await http.runWithClient(() async {
        await openSettings(tester);
        expect(
          find.text("You're using Gochano Life as a guest"),
          findsOneWidget,
        );
        expect(find.text('Create account'), findsOneWidget);
        expect(
          find.textContaining('By continuing you agree to our'),
          findsOneWidget,
        );

        // each caption + row, scrolling the list as needed
        for (final text in [
          'PREFERENCES',
          'Appearance',
          'Alarms & notifications',
          'Default reminder',
          'Snooze',
          'DATA & PRIVACY',
          'Export my data',
          'Privacy Policy',
          'Terms of Service',
          'Delete all my data',
          'HELP & FEEDBACK',
          'Contact support',
          'Send feedback',
          'Rate Gochano Life',
          'Share Gochano Life',
          'ABOUT',
          'Version',
          'Open-source licenses',
          'Refresh data',
        ]) {
          await scrollTo(tester, find.text(text));
          expect(find.text(text), findsOneWidget, reason: text);
          expect(
            tester.takeException(),
            isNull,
            reason: 'overflow while showing "$text"',
          );
        }
        await scrollTo(tester, find.textContaining('Gochano Life · v'));
        expect(find.textContaining('Gochano Life · v'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }, server.client);
    });
  }

  testWidgets(
    'signed-in hero shows the account and an Account group with sign out',
    (tester) async {
      setup(
        tester,
        prefs: {
          'token': 'account-token',
          'user': '{"id":"u1","name":"Hamim","email":"hamim@example.com"}',
        },
      );
      final server = FakeServer()
        ..user = {'id': 'u1', 'name': 'Hamim', 'email': 'hamim@example.com'};
      await http.runWithClient(() async {
        await openSettings(tester);
        expect(find.text('Hamim'), findsWidgets);
        expect(find.text('hamim@example.com'), findsOneWidget);
        expect(find.text('Synced'), findsOneWidget);
        expect(find.text("You're using Gochano Life as a guest"), findsNothing);
        await scrollTo(tester, find.text('Sign out'));
        expect(find.text('Sign out'), findsOneWidget);
        await scrollTo(tester, find.text('Delete account'));
        expect(find.text('Delete account'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }, server.client);
    },
  );

  testWidgets(
    'delete dialog: button disabled until DELETE is typed, then data is wiped and a guest starts',
    (tester) async {
      setup(tester);
      final server = FakeServer()..addTask('Water the plants');
      await http.runWithClient(() async {
        await openSettings(tester);
        expect(appState.tasks, isNotEmpty);

        await scrollTo(tester, find.text('Delete all my data'));
        await tester.tap(find.text('Delete all my data'));
        await settle(tester, 600);
        expect(find.text('Delete all my data?'), findsOneWidget);

        final btn = find.widgetWithText(FilledButton, 'Delete everything');
        expect(
          tester.widget<FilledButton>(btn).onPressed,
          isNull,
          reason: 'disabled before typing',
        );

        await tester.enterText(find.byType(TextField), 'delet');
        await settle(tester, 200);
        expect(
          tester.widget<FilledButton>(btn).onPressed,
          isNull,
          reason: 'the whole word is needed',
        );

        // any letter case works now (people type "delete" on a phone keyboard)
        await tester.enterText(find.byType(TextField), 'delete');
        await settle(tester, 200);
        expect(tester.widget<FilledButton>(btn).onPressed, isNotNull);

        await tester.tap(btn);
        await settle(tester, 2500);
        expect(server.requests, contains('DELETE /user/me'));
        expect(find.text('Delete all my data?'), findsNothing);
        expect(find.text('All your data was deleted'), findsOneWidget);
        expect(appState.tasks, isEmpty);
        expect(appState.isGuest, isTrue);
        expect(tester.takeException(), isNull);
      }, server.client);
    },
  );

  testWidgets('delete failure keeps the dialog open and shows the error', (
    tester,
  ) async {
    setup(tester);
    final server = FakeServer()
      ..addTask('Keep me')
      ..failDelete = true;
    await http.runWithClient(() async {
      await openSettings(tester);
      await scrollTo(tester, find.text('Delete all my data'));
      await tester.tap(find.text('Delete all my data'));
      await settle(tester, 600);
      await tester.enterText(find.byType(TextField), 'DELETE');
      await settle(tester, 200);
      await tester.tap(find.widgetWithText(FilledButton, 'Delete everything'));
      await settle(tester, 1500);
      expect(
        find.text('Delete all my data?'),
        findsOneWidget,
        reason: 'dialog stays open',
      );
      expect(find.text('Could not delete the account'), findsWidgets);
      expect(appState.tasks, isNotEmpty, reason: 'nothing was removed locally');
      expect(tester.takeException(), isNull);
    }, server.client);
  });

  testWidgets('Create account is blocked until the terms checkbox is ticked', (
    tester,
  ) async {
    setup(tester);
    final server = FakeServer();
    await http.runWithClient(() async {
      await openSettings(tester);
      await tester.tap(find.text('Create account'));
      await settle(tester, 800);
      await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Hamim');
      await tester.enterText(
        find.widgetWithText(TextField, 'Email'),
        'hamim@example.com',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Password'),
        'secret12',
      );
      await tester.ensureVisible(find.text('Create account').last);
      await tester.tap(find.text('Create account').last);
      await settle(tester, 600);
      expect(
        find.textContaining('Please accept the Terms of Service'),
        findsOneWidget,
      );
      expect(
        server.requests.where((r) => r == 'POST /auth/upgrade'),
        isEmpty,
        reason: 'no request without consent',
      );

      await tester.tap(find.byType(Checkbox));
      await settle(tester, 300);
      await tester.ensureVisible(find.text('Create account').last);
      await tester.tap(find.text('Create account').last);
      await settle(tester, 1500);
      expect(server.requests, contains('POST /auth/upgrade'));
      expect(appState.isGuest, isTrue, reason: 'the code comes first');
      await tester.enterText(
        find.byKey(const ValueKey('code-field')),
        FakeServer.otp,
      );
      await tester.tap(find.byKey(const ValueKey('verify-code')));
      await settle(tester, 2500);
      expect(appState.isGuest, isFalse);
      expect(tester.takeException(), isNull);
    }, server.client);
  });

  testWidgets(
    'Export my data calls the export endpoint and falls back to the clipboard when sharing is unavailable',
    (tester) async {
      setup(tester);
      final server = FakeServer()..addTask('Export me');
      String? clip;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            clip = (call.arguments as Map)['text'] as String?;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await http.runWithClient(() async {
        await openSettings(tester);
        await scrollTo(tester, find.text('Export my data'));
        await tester.tap(find.text('Export my data'));
        await settle(tester, 2000);
        expect(server.requests, contains('GET /user/me/export'));
        expect(
          clip,
          contains('Export me'),
          reason: 'share plugin is unavailable in tests → clipboard fallback',
        );
        expect(tester.takeException(), isNull);
      }, server.client);
    },
  );

  testWidgets(
    'prayer-time reminders switch is right in Settings and syncs with Prayer times',
    (tester) async {
      setup(tester);
      final server = FakeServer();
      await http.runWithClient(() async {
        await openSettings(tester);
        final sw = find.byKey(const ValueKey('settings-prayer-switch'));
        await scrollTo(tester, sw);
        expect(appState.prayerTimesEnabled, isTrue);
        expect(tester.widget<Switch>(sw).value, isTrue);
        await tester.tap(sw);
        await settle(tester, 400);
        expect(appState.prayerTimesEnabled, isFalse);
        expect(tester.widget<Switch>(sw).value, isFalse);
        // the Prayer times page shows the same state
        await tester.tap(find.byKey(const ValueKey('prayer-row')));
        await settle(tester, 1200);
        final page = find.descendant(
          of: find.byKey(const ValueKey('prayer-toggle')),
          matching: find.byType(Switch),
        );
        await tester.dragUntilVisible(
          find.byKey(const ValueKey('prayer-toggle')),
          find.byType(Scrollable).last,
          const Offset(0, -300),
        );
        expect(tester.widget<Switch>(page).value, isFalse);
        await tester.tap(page);
        await settle(tester, 400);
        expect(appState.prayerTimesEnabled, isTrue);
        await tester.pageBack();
        await settle(tester, 1000);
        expect(tester.widget<Switch>(sw).value, isTrue);
        expect(tester.takeException(), isNull);
      }, server.client);
    },
  );

  testWidgets('default reminder row opens a picker and saves the choice', (
    tester,
  ) async {
    setup(tester);
    final server = FakeServer();
    await http.runWithClient(() async {
      await openSettings(tester);
      await scrollTo(tester, find.text('Default reminder'));
      await tester.tap(find.text('Default reminder'));
      await settle(tester, 700);
      await tester.tap(find.byKey(const ValueKey('before-10')));
      await settle(tester, 300);
      await tester.tap(find.byKey(const ValueKey('after-5')));
      await settle(tester, 300);
      expect(appState.defaultRemind, 10);
      expect(appState.defaultRemindAfter, 5);
      await tester.tap(find.byKey(const ValueKey('default-remind-ok')));
      await settle(tester, 700);
      expect(
        find.text('10 minutes before · at the time · 5 minutes after'),
        findsOneWidget,
        reason: 'shown under the row title',
      );
      expect(tester.takeException(), isNull);
    }, server.client);
  });

  testWidgets(
    'Google button: not configured -> Firebase setup dialog (no crash), nothing sent to the server',
    (tester) async {
      setup(tester);
      final server = FakeServer();
      await http.runWithClient(() async {
        await openSettings(tester);
        final fake = _FakeGoogle()..fail = GoogleNotConfigured();
        appState.googleAuth = fake;
        await tester.tap(find.byKey(const ValueKey('google-signin')));
        await settle(tester, 800);
        expect(find.text('Google sign-in needs setup'), findsOneWidget);
        expect(find.textContaining('Authentication'), findsOneWidget);
        expect(find.textContaining('FIREBASE_API_KEY'), findsOneWidget);
        expect(find.textContaining('GOOGLE_SERVER_CLIENT_ID'), findsNothing);
        expect(server.requests.contains('POST /auth/google'), isFalse);
        await tester.tap(find.text('Got it'));
        await settle(tester, 500);
        expect(tester.takeException(), isNull);
      }, server.client);
    },
  );

  testWidgets(
    'Google button: cancelled -> silent; server 503 -> friendly message; success -> signed in',
    (tester) async {
      setup(tester);
      final server = FakeServer();
      await http.runWithClient(() async {
        await openSettings(tester);
        final fake = _FakeGoogle();
        appState.googleAuth = fake;

        fake.fail = GoogleCancelled();
        await tester.tap(find.byKey(const ValueKey('google-signin')));
        await settle(tester, 800);
        expect(find.byType(SnackBar), findsNothing);
        expect(find.text('Google sign-in needs setup'), findsNothing);

        server.googleUnavailable = true;
        fake.fail = null;
        await tester.tap(find.byKey(const ValueKey('google-signin')));
        await settle(tester, 800);
        expect(
          find.textContaining("isn't available right now"),
          findsOneWidget,
        );

        server.googleUnavailable = false;
        await tester.pump(const Duration(seconds: 4));
        await tester.tap(find.byKey(const ValueKey('google-signin')));
        await settle(tester, 1500);
        expect(appState.isGuest, isFalse);
        expect(fake.signOuts, 3);
      }, server.client);
    },
  );
}

class _FakeGoogle implements GoogleIdTokenSource {
  Object? fail;
  int signOuts = 0;

  @override
  Future<String> fetchIdToken() async {
    if (fail != null) throw fail!;
    return 'firebase-id-token';
  }

  @override
  Future<void> signOut() async => signOuts++;
}

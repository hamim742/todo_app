import 'dart:convert';

import 'package:app/main.dart';
import 'package:app/models/models.dart';
import 'package:app/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_backend.dart';
import 'session_test.dart' show FakeGoogle;

Map<String, dynamic> googleUser({bool withProvider = true}) => {
  'id': 'u1',
  'name': 'Google Person',
  'email': 'g.person@gmail.com',
  'picture': 'https://example.com/pic.png',
  if (withProvider) 'provider': 'google',
};

Future<void> settle(WidgetTester t, [int ms = 1500]) async {
  for (var i = 0; i < ms ~/ 100; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  group('SessionUser.provider', () {
    test('parses what the server sends', () {
      for (final p in ['guest', 'password', 'google']) {
        final u = SessionUser.fromJson({
          'id': '1',
          'name': 'n',
          'email': 'a@b.c',
          'provider': p,
        });
        expect(u.provider, p);
        expect(u.providerKnown, isTrue);
      }
      expect(SessionUser.fromJson(googleUser()).isGoogle, isTrue);
      expect(
        SessionUser.fromJson(googleUser()).picture,
        'https://example.com/pic.png',
      );
    });

    test(
      'legacy sessions without `provider` fall back to guest / password',
      () {
        final guest = SessionUser.fromJson({
          'id': '1',
          'name': 'Guest',
          'email': 'x@guest.local',
        });
        expect(guest.provider, 'guest');
        expect(guest.providerKnown, isFalse);
        final acct = SessionUser.fromJson(googleUser(withProvider: false));
        expect(
          acct.provider,
          'password',
          reason: 'unknown -> assume e-mail until the server tells us',
        );
        expect(acct.isGoogle, isFalse);
        expect(acct.providerKnown, isFalse);
      },
    );

    test('empty / non-string provider is treated as unknown', () {
      expect(
        SessionUser.fromJson({
          'id': '1',
          'name': 'n',
          'email': 'a@b.c',
          'provider': '',
        }).providerKnown,
        isFalse,
      );
      expect(
        SessionUser.fromJson({
          'id': '1',
          'name': 'n',
          'email': 'a@b.c',
          'provider': 7,
        }).providerKnown,
        isFalse,
      );
    });

    test('is persisted only when known, and survives copyWith', () {
      final known = SessionUser.fromJson(googleUser());
      expect(known.toJson()['provider'], 'google');
      expect(SessionUser.fromJson(known.toJson()).isGoogle, isTrue);
      expect(known.copyWith(name: 'New').isGoogle, isTrue);
      final unknown = SessionUser.fromJson(googleUser(withProvider: false));
      expect(unknown.toJson().containsKey('provider'), isFalse);
    });
  });

  group('profile refresh', () {
    Future<AppState> startWithSaved(
      FakeServer server,
      Map<String, dynamic> saved,
    ) async {
      SharedPreferences.setMockInitialValues({
        'notifAsked': true,
        'token': 'account-token',
        'user': jsonEncode(saved),
      });
      final s = AppState();
      await s.start();
      s.stopTicker();
      await Future<void>.delayed(
        const Duration(milliseconds: 80),
      ); // the silent profile refresh
      return s;
    }

    test('an install saved before `provider` existed learns it (and the picture) on start', () async {
      final server = FakeServer()..user = googleUser();
      await http.runWithClient(() async {
        final s = await startWithSaved(server, {
          'id': 'u1',
          'name': 'Google Person',
          'email': 'g.person@gmail.com',
        });
        expect(server.requests, contains('GET /user/me'));
        expect(s.user!.isGoogle, isTrue);
        expect(s.user!.picture, 'https://example.com/pic.png');
        final saved = jsonDecode(
          (await SharedPreferences.getInstance()).getString('user')!,
        ) as Map<String, dynamic>;
        expect(
          saved['provider'],
          'google',
          reason: 'persisted for the next start',
        );
      }, server.client);
    });

    test(
      'a saved user that already has `provider` does not trigger a refresh',
      () async {
        final server = FakeServer()..user = googleUser();
        await http.runWithClient(() async {
          final s = await startWithSaved(server, googleUser());
          expect(server.requests, isNot(contains('GET /user/me')));
          expect(s.user!.isGoogle, isTrue);
        }, server.client);
      },
    );

    test('a failing refresh is silent and keeps the saved user', () async {
      final server = FakeServer()
        ..user = googleUser()
        ..failMe = true;
      await http.runWithClient(() async {
        final s = await startWithSaved(server, {
          'id': 'u1',
          'name': 'Saved Name',
          'email': 'g.person@gmail.com',
        });
        expect(s.user!.name, 'Saved Name');
        expect(s.user!.providerKnown, isFalse);
        expect(s.error, isNull);
      }, server.client);
    });

    test('refreshes once after a Google sign-in', () async {
      final server = FakeServer();
      await http.runWithClient(() async {
        SharedPreferences.setMockInitialValues({'notifAsked': true});
        final s = AppState();
        await s.start();
        s.stopTicker();
        s.googleAuth = FakeGoogle();
        server.requests.clear();
        await s.signInWithGoogle();
        await Future<void>.delayed(const Duration(milliseconds: 80));
        expect(server.requests.where((r) => r == 'GET /user/me').length, 1);
        expect(s.user!.isGoogle, isTrue);
      }, server.client);
    });

    test('change-password on a Google account surfaces the server message', () async {
      final server = FakeServer()..googleOnlyPassword = true;
      await http.runWithClient(() async {
        SharedPreferences.setMockInitialValues({'notifAsked': true});
        final s = AppState();
        await s.start();
        s.stopTicker();
        expect(
          await s.changePassword('x', 'newpass12'),
          'This account signs in with Google, so it has no password to change.',
        );
      }, server.client);
    });
  });

  group('Settings UI', () {
    void setup(WidgetTester tester, Map<String, dynamic> saved) {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      appState.resetForTest();
      addTearDown(() {
        appState.resetForTest();
        tester.view.reset();
      });
      SharedPreferences.setMockInitialValues({
        'notifAsked': true,
        'token': 'account-token',
        'user': jsonEncode(saved),
      });
    }

    Future<void> openSettings(WidgetTester tester) async {
      await tester.pumpWidget(const TodoApp());
      appState.start();
      await settle(tester, 2500);
      await tester.tap(find.text('Settings').last);
      await settle(tester, 1200);
    }

    testWidgets('Google account: pill + info line, no "Change password"', (
      tester,
    ) async {
      setup(tester, googleUser());
      final server = FakeServer()..user = googleUser();
      await http.runWithClient(() async {
        await openSettings(tester);
        expect(find.text('Signed in with Google'), findsOneWidget);
        expect(find.text('Synced'), findsOneWidget);
        expect(find.text('Google Person'), findsWidgets);
        expect(
          find.text(
            "You sign in with Google — there's no separate password to manage.",
          ),
          findsOneWidget,
        );
        expect(find.text('Change password'), findsNothing);
        expect(find.text('Change name'), findsOneWidget);
        expect(find.text('Sign out'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }, server.client);
    });

    testWidgets(
      'an old install (no provider saved) becomes a Google account after the refresh',
      (tester) async {
        setup(tester, googleUser(withProvider: false));
        final server = FakeServer()..user = googleUser();
        await http.runWithClient(() async {
          await openSettings(tester);
          expect(find.text('Signed in with Google'), findsOneWidget);
          expect(find.text('Change password'), findsNothing);
        }, server.client);
      },
    );

    testWidgets(
      'email/password account keeps "Change password" and shows the e-mail pill',
      (tester) async {
        final acct = {
          'id': 'u1',
          'name': 'Hamim',
          'email': 'me@example.com',
          'provider': 'password',
        };
        setup(tester, acct);
        final server = FakeServer()..user = acct;
        await http.runWithClient(() async {
          await openSettings(tester);
          expect(find.text('Signed in with email'), findsOneWidget);
          expect(find.text('Change password'), findsOneWidget);
          expect(find.textContaining("no separate password"), findsNothing);
          expect(find.text('Signed in with Google'), findsNothing);
          expect(tester.takeException(), isNull);
        }, server.client);
      },
    );

    testWidgets(
      'a stale "Change password" attempt shows the server message in the dialog',
      (tester) async {
        final acct = {
          'id': 'u1',
          'name': 'Hamim',
          'email': 'me@example.com',
          'provider': 'password',
        };
        setup(tester, acct);
        final server = FakeServer()
          ..user = acct
          ..googleOnlyPassword = true;
        await http.runWithClient(() async {
          await openSettings(tester);
          await tester.tap(find.text('Change password'));
          await settle(tester, 600);
          await tester.enterText(find.byType(TextField).first, 'whatever');
          await tester.enterText(find.byType(TextField).last, 'newpass12');
          await tester.tap(find.text('Change'));
          await settle(tester, 600);
          expect(
            find.text(
              'This account signs in with Google, so it has no password to change.',
            ),
            findsOneWidget,
          );
        }, server.client);
      },
    );
  });
}

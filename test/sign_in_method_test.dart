import 'dart:convert';

import 'package:app/main.dart';
import 'package:app/models/models.dart';
import 'package:app/services/api_client.dart';
import 'package:app/state/app_state.dart';
import 'package:app/utils/sign_in_method.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_backend.dart';
import 'session_test.dart' show FakeGoogle;

Future<void> settle(WidgetTester t, [int ms = 1500]) async {
  for (var i = 0; i < ms ~/ 100; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  group('signInPillFor (hero pill)', () {
    test('a known method wins over the account type', () {
      // an account with a password AND Google, signed in with Google this time
      expect(
        signInPillFor(method: 'google', provider: 'password', hasGoogle: true),
        SignInPill.google,
      );
      // ...and signed in with email this time
      expect(
        signInPillFor(method: 'email', provider: 'password', hasGoogle: true),
        SignInPill.email,
      );
      expect(
        signInPillFor(method: 'email', provider: 'google', hasGoogle: true),
        SignInPill.email,
      );
      expect(
        signInPillFor(method: 'google', provider: 'google', hasGoogle: true),
        SignInPill.google,
      );
      expect(
        signInPillFor(method: 'email', provider: 'password', hasGoogle: false),
        SignInPill.email,
      );
    });

    test(
      'an unknown method (old saved session) is derived from the account',
      () {
        expect(
          signInPillFor(method: null, provider: 'google', hasGoogle: true),
          SignInPill.google,
        );
        expect(
          signInPillFor(method: null, provider: 'password', hasGoogle: true),
          SignInPill.both,
        );
        expect(
          signInPillFor(method: null, provider: 'password', hasGoogle: false),
          SignInPill.email,
        );
        expect(
          signInPillFor(method: '', provider: 'password', hasGoogle: false),
          SignInPill.email,
        );
        expect(
          signInPillFor(method: 'weird', provider: 'password', hasGoogle: true),
          SignInPill.both,
        );
      },
    );
  });

  group('accountNoteFor (info line)', () {
    test('google-only, both, and nothing to say', () {
      expect(
        accountNoteFor(provider: 'google', hasGoogle: true),
        AccountNote.googleOnly,
      );
      expect(
        accountNoteFor(provider: 'password', hasGoogle: true),
        AccountNote.passwordAndGoogle,
      );
      expect(accountNoteFor(provider: 'password', hasGoogle: false), isNull);
      expect(accountNoteFor(provider: 'guest', hasGoogle: false), isNull);
    });
    test('texts match the web wording', () {
      expect(
        accountNoteText(AccountNote.googleOnly),
        "You sign in with Google — there's no separate password to manage.",
      );
      expect(
        accountNoteText(AccountNote.passwordAndGoogle),
        'This account has both a password and Google sign-in — you can use either.',
      );
    });
  });

  group('SessionUser.hasGoogle', () {
    test('parsed, persisted, defaults to false, survives copyWith', () {
      expect(
        SessionUser.fromJson({'id': '1', 'name': 'n', 'email': 'a@b.c'})
            .hasGoogle,
        isFalse,
      );
      final u = SessionUser.fromJson({
        'id': '1',
        'name': 'n',
        'email': 'a@b.c',
        'provider': 'password',
        'hasGoogle': true,
      });
      expect(u.hasGoogle, isTrue);
      expect(u.toJson()['hasGoogle'], true);
      expect(SessionUser.fromJson(u.toJson()).hasGoogle, isTrue);
      expect(u.copyWith(name: 'x').hasGoogle, isTrue);
    });
  });

  group('AppState.signInMethod persistence', () {
    Future<AppState> started(FakeServer server) async {
      SharedPreferences.setMockInitialValues({'notifAsked': true});
      final s = AppState();
      await s.start();
      s.stopTicker();
      s.googleAuth = FakeGoogle();
      return s;
    }

    Future<String?> stored() async =>
        (await SharedPreferences.getInstance()).getString(kSignInMethodKey);

    test('a guest has no method', () async {
      final server = FakeServer();
      await http.runWithClient(() async {
        final s = await started(server);
        expect(s.signInMethod, isNull);
        expect(await stored(), isNull);
      }, server.client);
    });

    test('email sign-in -> "email"; Google sign-in -> "google" (saved and exposed)', () async {
      final server = FakeServer();
      await http.runWithClient(() async {
        final s = await started(server);
        await s.signIn(email: FakeServer.accountEmail, password: 'secret12');
        expect(s.signInMethod, 'email');
        expect(await stored(), 'email');
        await s.signOut();
        await s.signInWithGoogle();
        expect(s.signInMethod, 'google');
        expect(await stored(), 'google');
      }, server.client);
    });

    test('email sign-up (guest upgrade) -> "email"', () async {
      final server = FakeServer();
      await http.runWithClient(() async {
        final s = await started(server);
        await s.startSignup(
          name: 'Hamim',
          email: 'new@example.com',
          password: 'secret12',
        );
        await s.verifySignup(email: 'new@example.com', otp: FakeServer.otp);
        expect(s.signInMethod, 'email');
        expect(await stored(), 'email');
      }, server.client);
    });

    test('a failed sign-in does not record a method', () async {
      final server = FakeServer();
      await http.runWithClient(() async {
        final s = await started(server);
        await s.signIn(email: FakeServer.accountEmail, password: 'wrong');
        expect(s.signInMethod, isNull);
        final g = FakeGoogle()..fail = ApiException('Google sign-in failed');
        s.googleAuth = g;
        await s.signInWithGoogle();
        expect(s.signInMethod, isNull);
      }, server.client);
    });

    test('is restored on the next start', () async {
      final server = FakeServer();
      await http.runWithClient(() async {
        SharedPreferences.setMockInitialValues({
          'notifAsked': true,
          'token': 'account-token',
          'user': jsonEncode({
            'id': 'u1',
            'name': 'Hamim',
            'email': 'me@example.com',
            'provider': 'password',
            'hasGoogle': true,
          }),
          kSignInMethodKey: 'google',
        });
        server.user = {
          'id': 'u1',
          'name': 'Hamim',
          'email': 'me@example.com',
          'provider': 'password',
          'hasGoogle': true,
        };
        final s = AppState();
        await s.start();
        s.stopTicker();
        expect(s.signInMethod, 'google');
      }, server.client);
    });

    test('cleared on sign-out', () async {
      final server = FakeServer();
      await http.runWithClient(() async {
        final s = await started(server);
        await s.signInWithGoogle();
        expect(s.signInMethod, 'google');
        await s.signOut();
        expect(s.signInMethod, isNull);
        expect(await stored(), isNull);
      }, server.client);
    });

    test('cleared on account deletion', () async {
      final server = FakeServer();
      await http.runWithClient(() async {
        final s = await started(server);
        await s.signIn(email: FakeServer.accountEmail, password: 'secret12');
        expect(await s.deleteAccount(), isNull);
        expect(s.signInMethod, isNull);
        expect(await stored(), isNull);
      }, server.client);
    });

    test('cleared when the account session expires', () async {
      final server = FakeServer();
      await http.runWithClient(() async {
        final s = await started(server);
        await s.signIn(email: FakeServer.accountEmail, password: 'secret12');
        expect(s.signInMethod, 'email');
        server.rejectAccountTokens = true;
        await s.refresh();
        await Future<void>.delayed(const Duration(milliseconds: 200));
        expect(s.isGuest, isTrue);
        expect(s.signInMethod, isNull);
        expect(await stored(), isNull);
      }, server.client);
    });

    test('cleared when a fresh guest session starts', () async {
      final server = FakeServer();
      await http.runWithClient(() async {
        SharedPreferences.setMockInitialValues({
          'notifAsked': true,
          kSignInMethodKey: 'google',
        });
        final s = AppState();
        await s.start(); // no token -> new guest
        s.stopTicker();
        expect(s.isGuest, isTrue);
        expect(s.signInMethod, isNull);
        expect(await stored(), isNull);
      }, server.client);
    });
  });

  group('Settings UI (password + Google account)', () {
    void setup(
      WidgetTester tester,
      Map<String, dynamic> saved, {
      String? method,
    }) {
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
        kSignInMethodKey: ?method,
      });
    }

    Future<void> openSettings(WidgetTester tester) async {
      await tester.pumpWidget(const TodoApp());
      appState.start();
      await settle(tester, 2500);
      await tester.tap(find.text('Settings').last);
      await settle(tester, 1200);
    }

    final dual = {
      'id': 'u1',
      'name': 'Hamim',
      'email': 'me@example.com',
      'provider': 'password',
      'hasGoogle': true,
      'picture': 'https://example.com/pic.png',
    };

    testWidgets(
      'both methods, signed in via Google: Google pill, both-methods note, Change password stays',
      (tester) async {
        setup(tester, dual, method: 'google');
        final server = FakeServer()..user = dual;
        await http.runWithClient(() async {
          await openSettings(tester);
          expect(find.text('Signed in with Google'), findsOneWidget);
          expect(find.text('Signed in with email'), findsNothing);
          expect(
            find.text(
              'This account has both a password and Google sign-in — you can use either.',
            ),
            findsOneWidget,
          );
          expect(find.text('Change password'), findsOneWidget);
          expect(tester.takeException(), isNull);
        }, server.client);
      },
    );

    testWidgets(
      'both methods, signed in with email: e-mail pill, note and Change password',
      (tester) async {
        setup(tester, dual, method: 'email');
        final server = FakeServer()..user = dual;
        await http.runWithClient(() async {
          await openSettings(tester);
          expect(find.text('Signed in with email'), findsOneWidget);
          expect(
            find.text(
              'This account has both a password and Google sign-in — you can use either.',
            ),
            findsOneWidget,
          );
          expect(find.text('Change password'), findsOneWidget);
        }, server.client);
      },
    );

    testWidgets(
      'both methods, old session without a recorded method: neutral "Email + Google" pill',
      (tester) async {
        setup(tester, dual);
        final server = FakeServer()..user = dual;
        await http.runWithClient(() async {
          await openSettings(tester);
          expect(find.text('Email + Google'), findsOneWidget);
          expect(find.text('Change password'), findsOneWidget);
        }, server.client);
      },
    );

    testWidgets('google-only account hides Change password', (tester) async {
      final g = {
        'id': 'u1',
        'name': 'Goo',
        'email': 'g@gmail.com',
        'provider': 'google',
        'hasGoogle': true,
      };
      setup(tester, g, method: 'google');
      final server = FakeServer()..user = g;
      await http.runWithClient(() async {
        await openSettings(tester);
        expect(find.text('Signed in with Google'), findsOneWidget);
        expect(
          find.text(
            "You sign in with Google — there's no separate password to manage.",
          ),
          findsOneWidget,
        );
        expect(find.text('Change password'), findsNothing);
      }, server.client);
    });

    testWidgets(
      'email-only account is unchanged: e-mail pill, Change password, no note',
      (tester) async {
        final e = {
          'id': 'u1',
          'name': 'Hamim',
          'email': 'me@example.com',
          'provider': 'password',
          'hasGoogle': false,
        };
        setup(tester, e, method: 'email');
        final server = FakeServer()..user = e;
        await http.runWithClient(() async {
          await openSettings(tester);
          expect(find.text('Signed in with email'), findsOneWidget);
          expect(find.text('Change password'), findsOneWidget);
          expect(find.textContaining('both a password'), findsNothing);
          expect(find.textContaining('no separate password'), findsNothing);
        }, server.client);
      },
    );

    testWidgets(
      'signing in with Google on a dual account updates the pill to "Signed in with Google"',
      (tester) async {
        setup(tester, {
          'id': 'g1',
          'name': 'Guest',
          'email': 'g@guest.local',
          'provider': 'guest',
        });
        final server = FakeServer()
          ..dualAccount = true
          ..user = {
            'id': 'g1',
            'name': 'Guest',
            'email': 'g@guest.local',
            'provider': 'guest',
          };
        await http.runWithClient(() async {
          await openSettings(tester);
          appState.googleAuth = FakeGoogle();
          await appState.signInWithGoogle();
          await settle(tester, 600);
          expect(appState.signInMethod, 'google');
          expect(find.text('Signed in with Google'), findsOneWidget);
          expect(find.text('Change password'), findsOneWidget);
        }, server.client);
      },
    );
  });
}

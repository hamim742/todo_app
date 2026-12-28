import 'package:app/models/models.dart';
import 'package:app/services/api_client.dart';
import 'package:app/services/firebase_google.dart';
import 'package:app/state/app_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart' show ThemeMode;
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_backend.dart';

Future<AppState> started(FakeServer server) async {
  final s = AppState();
  await s.start();
  s.stopTicker();
  return s;
}

/// Stands in for the Firebase Google sign-in screen.
class FakeGoogle implements GoogleIdTokenSource {
  String token = 'fake-id-token';
  Object? fail;
  int signOuts = 0;

  @override
  Future<String> fetchIdToken() async {
    if (fail != null) throw fail!;
    return token;
  }

  @override
  Future<void> signOut() async => signOuts++;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({'notifAsked': true}));

  group('guest detection', () {
    test('guest emails', () {
      expect(isGuestEmail('guest-abc@guest.local'), isTrue);
      expect(isGuestEmail('GUEST-ABC@GUEST.LOCAL'), isTrue);
      expect(isGuestEmail('me@example.com'), isFalse);
      expect(
        SessionUser.fromJson({'id': '1', 'name': 'G', 'email': 'x@guest.local'})
            .isGuest,
        isTrue,
      );
    });

    test('SessionUser json round trip keeps the picture', () {
      const u = SessionUser(
        id: '1',
        name: 'A',
        email: 'a@b.co',
        picture: 'http://p/x.png',
      );
      final back = SessionUser.fromJson(u.toJson());
      expect(back.picture, 'http://p/x.png');
      expect(back.isGuest, isFalse);
    });
  });

  group('settings persistence', () {
    test('theme mode and default reminder survive a restart', () async {
      final a = AppState();
      await a.loadSettings();
      expect(
        a.themeMode.value,
        ThemeMode.light,
      ); // the default for a new install
      expect(a.defaultRemind, 0);
      await a.setThemeMode(ThemeMode.dark);
      await a.setDefaultRemind(30);

      final b = AppState();
      await b.loadSettings();
      expect(b.themeMode.value, ThemeMode.dark);
      expect(b.defaultRemind, 30);
    });

    test(
      'no saved or an unknown theme value means light; a saved choice is kept',
      () {
        expect(AppState.parseThemeMode('nonsense'), ThemeMode.light);
        expect(AppState.parseThemeMode(null), ThemeMode.light);
        expect(AppState.parseThemeMode('system'), ThemeMode.system);
        expect(AppState.parseThemeMode('dark'), ThemeMode.dark);
      },
    );
  });

  group('accounts', () {
    test(
      'create account upgrades the guest in place and keeps tasks',
      () async {
        final server = FakeServer()
          ..addTask('A')
          ..addTask('B');
        await http.runWithClient(() async {
          final s = await started(server);
          expect(s.isGuest, isTrue);
          expect(s.tasks.length, 2);
          final r = await s.startSignup(
            name: 'Hamim',
            email: 'h@example.com',
            password: 'secret12',
          );
          expect(r.ok, isTrue);
          expect(s.isGuest, isTrue, reason: 'nothing changes before the code');
          final bad = await s.verifySignup(
            email: 'h@example.com',
            otp: '000000',
          );
          expect(bad.ok, isFalse);
          expect(bad.error, contains('Incorrect code'));
          final o = await s.verifySignup(
            email: 'h@example.com',
            otp: FakeServer.otp,
          );
          expect(o.ok, isTrue);
          expect(s.isGuest, isFalse);
          expect(s.user!.name, 'Hamim');
          expect(s.tasks.length, 2);
          expect(server.requests, contains('POST /auth/upgrade'));
        }, server.client);
      },
    );

    test(
      'duplicate email surfaces the server message and stays a guest',
      () async {
        final server = FakeServer();
        await http.runWithClient(() async {
          final s = await started(server);
          final o = await s.startSignup(
            name: 'X',
            email: 'taken@example.com',
            password: 'secret12',
          );
          expect(o.ok, isFalse);
          expect(o.error, contains('already exists'));
          expect(s.isGuest, isTrue);
        }, server.client);
      },
    );

    test('sign in sends guestToken only when asked to bring tasks', () async {
      final server = FakeServer()..addTask('A');
      await http.runWithClient(() async {
        final s = await started(server);
        final o = await s.signIn(
          email: FakeServer.accountEmail,
          password: 'secret12',
          bringTasks: false,
        );
        expect(o.ok, isTrue);
        expect(
          server.bodies['POST /auth/login']!.containsKey('guestToken'),
          isFalse,
        );
        expect(o.merged, 0);
      }, server.client);

      // fresh device (clean prefs) that has tasks: now bring them along
      SharedPreferences.setMockInitialValues({'notifAsked': true});
      final server2 = FakeServer()
        ..addTask('B')
        ..addTask('C');
      await http.runWithClient(() async {
        final s = await started(server2);
        final o = await s.signIn(
          email: FakeServer.accountEmail,
          password: 'secret12',
          bringTasks: true,
        );
        expect(
          server2.bodies['POST /auth/login']!['guestToken'],
          'guest-token',
        );
        expect(o.merged, 2);
      }, server2.client);
    });

    test(
      'wrong password: error, no state change, no silent guest re-login loop',
      () async {
        final server = FakeServer();
        await http.runWithClient(() async {
          final s = await started(server);
          final guestCalls = server.requests
              .where((r) => r == 'POST /auth/guest')
              .length;
          final o = await s.signIn(
            email: FakeServer.accountEmail,
            password: 'bad-pass',
          );
          expect(o.error, 'Invalid credentials');
          expect(s.isGuest, isTrue);
          expect(
            server.requests.where((r) => r == 'POST /auth/guest').length,
            guestCalls,
          );
        }, server.client);
      },
    );

    test('Google: needs-setup, cancelled and success', () async {
      final server = FakeServer()..addTask('A');
      await http.runWithClient(() async {
        final s = await started(server);
        final fake = FakeGoogle();
        s.googleAuth = fake;

        fake.fail = GoogleNotConfigured();
        expect((await s.signInWithGoogle()).needsSetup, isTrue);
        expect(server.requests.contains('POST /auth/google'), isFalse);
        fake.fail = GoogleCancelled();
        final cancelled = await s.signInWithGoogle();
        expect(cancelled.cancelled, isTrue);
        expect(cancelled.error, isNull); // silent: the UI shows nothing
        expect(s.isGuest, isTrue);
        fake.fail = ApiException('boom');
        expect((await s.signInWithGoogle()).error, 'boom');
        expect(
          fake.signOuts,
          3,
          reason: 'Firebase client session is dropped after every attempt',
        );

        fake.fail = null;
        fake.token = 'id-token-123';
        final o = await s.signInWithGoogle();
        expect(o.ok, isTrue);
        expect(o.merged, 1);
        expect(s.user!.email, 'g.person@gmail.com');
        expect(server.bodies['POST /auth/google']!['idToken'], 'id-token-123');
        expect(
          server.bodies['POST /auth/google']!['guestToken'],
          isNotNull,
          reason: 'guest -> tasks come along',
        );
        expect(fake.signOuts, 4);
      }, server.client);
    });

    test(
      'Google: signing in again while already signed in sends no guestToken',
      () async {
        final server = FakeServer()..addTask('A');
        await http.runWithClient(() async {
          final s = await started(server);
          final fake = FakeGoogle()..token = 't1';
          s.googleAuth = fake;
          expect((await s.signInWithGoogle()).ok, isTrue);
          expect(s.isGuest, isFalse);
          server.bodies.remove('POST /auth/google');
          fake.token = 't2';
          await s.signInWithGoogle();
          expect(
            server.bodies['POST /auth/google']!.containsKey('guestToken'),
            isFalse,
          );
          expect(fake.signOuts, 2);
        }, server.client);
      },
    );

    test('Google: backend without Firebase credentials (503) gives a friendly message and still signs out', () async {
      final server = FakeServer()..googleUnavailable = true;
      await http.runWithClient(() async {
        final s = await started(server);
        final fake = FakeGoogle()..token = 'x';
        s.googleAuth = fake;
        final o = await s.signInWithGoogle();
        expect(o.ok, isFalse);
        expect(o.error, contains("isn't available right now"));
        expect(o.error, isNot(contains('503')));
        expect(s.isGuest, isTrue);
        expect(fake.signOuts, 1);
      }, server.client);
    });

    test('sign out returns to an empty guest session', () async {
      final server = FakeServer()..addTask('A');
      await http.runWithClient(() async {
        final s = await started(server);
        await s.signIn(
          email: FakeServer.accountEmail,
          password: 'secret12',
          bringTasks: true,
        );
        expect(s.isGuest, isFalse);
        await s.signOut();
        expect(s.isGuest, isTrue);
        expect(s.tasks, isEmpty);
        expect(s.goals, isEmpty);
        expect(s.status, StartStatus.ready);
      }, server.client);
    });

    test('expired ACCOUNT token never hides data silently: falls back to guest and notifies', () async {
      final server = FakeServer();
      await http.runWithClient(() async {
        final s = await started(server);
        var notified = 0;
        s.onSessionExpired = () => notified++;
        await s.signIn(email: FakeServer.accountEmail, password: 'secret12');
        expect(s.isGuest, isFalse);

        server.rejectAccountTokens = true;
        await s.refresh();
        await Future<void>.delayed(const Duration(milliseconds: 200));
        expect(notified, 1);
        expect(s.isGuest, isTrue);
      }, server.client);
    });

    test('update name and change password', () async {
      final server = FakeServer();
      await http.runWithClient(() async {
        final s = await started(server);
        await s.signIn(email: FakeServer.accountEmail, password: 'secret12');
        expect(await s.updateName('New Name'), isNull);
        expect(s.user!.name, 'New Name');
        expect(
          await s.changePassword('wrong', 'newpass1'),
          'Old password does not match',
        );
        expect(await s.changePassword('secret12', 'newpass1'), isNull);
      }, server.client);
    });
  });
}

import 'dart:async';

import 'package:app/l10n/lang.dart';
import 'package:app/main.dart';
import 'package:app/models/models.dart';
import 'package:app/screens/forgot_password_dialog.dart';
import 'package:app/services/api_client.dart';
import 'package:app/theme.dart';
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

/// Hosts the dialog the way the app opens it (button → showAppDialog).
Widget _host({String email = '', Future<String?> Function(String)? send}) =>
    MaterialApp(
      theme: buildTheme(Brightness.light),
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) =>
                    ForgotPasswordDialog(initialEmail: email, send: send),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );

void main() {
  group('SessionUser.isVerified', () {
    test('parsed when present, null when the server leaves it out', () {
      expect(
        SessionUser.fromJson({'id': '1', 'name': 'n', 'email': 'a@b.c'})
            .isVerified,
        isNull,
      );
      expect(
        SessionUser.fromJson({
          'id': '1',
          'name': 'n',
          'email': 'a@b.c',
          'isVerified': true,
        }).isVerified,
        isTrue,
      );
      expect(
        SessionUser.fromJson({
          'id': '1',
          'name': 'n',
          'email': 'a@b.c',
          'isVerified': false,
        }).isVerified,
        isFalse,
      );
      expect(
        SessionUser.fromJson({
          'id': '1',
          'name': 'n',
          'email': 'a@b.c',
          'isVerified': 'yes',
        }).isVerified,
        isNull,
      );
    });

    test('persisted, survives copyWith, absent from JSON when unknown', () {
      final u = SessionUser.fromJson({
        'id': '1',
        'name': 'n',
        'email': 'a@b.c',
        'provider': 'password',
        'isVerified': false,
      });
      expect(u.toJson()['isVerified'], false);
      expect(SessionUser.fromJson(u.toJson()).isVerified, isFalse);
      expect(u.copyWith(name: 'x').isVerified, isFalse);
      expect(
        const SessionUser(
          id: '1',
          name: 'n',
          email: 'a@b.c',
        ).toJson().containsKey('isVerified'),
        isFalse,
      );
    });

    test('only an unconfirmed e-mail + password account needs confirming', () {
      SessionUser u(String provider, bool? v, [String email = 'a@b.c']) =>
          SessionUser(
            id: '1',
            name: 'n',
            email: email,
            provider: provider,
            isVerified: v,
          );
      expect(u('password', false).needsEmailVerification, isTrue);
      expect(u('password', true).needsEmailVerification, isFalse);
      expect(
        u('password', null).needsEmailVerification,
        isFalse,
        reason: 'unknown → no nagging',
      );
      expect(u('google', false).needsEmailVerification, isFalse);
      expect(
        u('guest', false, 'x@guest.local').needsEmailVerification,
        isFalse,
      );
    });
  });

  group('ForgotPasswordDialog', () {
    testWidgets('prefilled → loading → "check your email" with the Spam tip', (
      tester,
    ) async {
      final gate = Completer<String?>();
      final sent = <String>[];
      await tester.pumpWidget(
        _host(
          email: ' me@example.com ',
          send: (e) {
            sent.add(e);
            return gate.future;
          },
        ),
      );
      await tester.tap(find.text('open'));
      await settle(tester, 500);

      expect(find.text('Forgot password?'), findsOneWidget);
      expect(find.widgetWithText(TextField, 'Email'), findsOneWidget);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'me@example.com',
      );

      await tester.tap(find.text('Send link'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(sent, ['me@example.com']);
      expect(
        find.byType(CircularProgressIndicator),
        findsOneWidget,
        reason: 'button shows loading',
      );
      expect(tester.widget<TextField>(find.byType(TextField)).enabled, isFalse);

      gate.complete(null);
      await settle(tester, 600);
      expect(find.text('Check your email'), findsOneWidget);
      expect(find.textContaining('me@example.com'), findsOneWidget);
      expect(find.textContaining('Spam'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);

      await tester.tap(find.text('OK'));
      await settle(tester, 500);
      expect(find.text('Check your email'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'invalid e-mail is caught locally; a server error keeps the form open',
      (tester) async {
        var calls = 0;
        await tester.pumpWidget(
          _host(
            send: (_) async {
              calls++;
              return 'Cannot reach the server';
            },
          ),
        );
        await tester.tap(find.text('open'));
        await settle(tester, 500);

        await tester.tap(find.text('Send link'));
        await settle(tester, 300);
        expect(find.text('Enter a valid email address'), findsOneWidget);
        expect(calls, 0);

        await tester.enterText(find.byType(TextField), 'me@example.com');
        await settle(tester, 200);
        expect(find.text('Enter a valid email address'), findsNothing);
        await tester.tap(find.text('Send link'));
        await settle(tester, 500);
        expect(calls, 1);
        expect(find.text('Cannot reach the server'), findsOneWidget);
        expect(
          find.text('Forgot password?'),
          findsOneWidget,
          reason: 'still on the form, can retry',
        );
        expect(find.text('Check your email'), findsNothing);
      },
    );

    testWidgets('Bangla texts', (tester) async {
      appLang.value = AppLang.bn;
      addTearDown(() => appLang.value = AppLang.en);
      await tester.pumpWidget(
        _host(email: 'me@example.com', send: (_) async => null),
      );
      await tester.tap(find.text('open'));
      await settle(tester, 500);
      expect(find.text('পাসওয়ার্ড ভুলে গেছেন?'), findsOneWidget);
      await tester.tap(find.text('লিংক পাঠান'));
      await settle(tester, 600);
      expect(find.text('ইমেইল দেখুন'), findsOneWidget);
      expect(find.textContaining('স্প্যাম'), findsOneWidget);
      expect(find.textContaining('৩০ মিনিট'), findsOneWidget);
    });
  });

  test('new server messages are shown in Bangla', () {
    appLang.value = AppLang.bn;
    addTearDown(() => appLang.value = AppLang.en);
    expect(
      localizeServerMessage(
        'This reset link is invalid or has expired. Please request a new one.',
      ),
      contains('মেয়াদ শেষ'),
    );
    expect(
      localizeServerMessage('Password must be at least 6 characters'),
      'পাসওয়ার্ড কমপক্ষে ৬ অক্ষরের হতে হবে',
    );
  });

  group('in the app', () {
    void setup(WidgetTester tester) {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      appState.resetForTest();
      addTearDown(() {
        appState.resetForTest();
        tester.view.reset();
      });
      SharedPreferences.setMockInitialValues({'notifAsked': true});
    }

    testWidgets(
      'sign-in sheet → "Forgot password?" → request sent with the typed e-mail and UI language',
      (tester) async {
        setup(tester);
        final server = FakeServer();
        await http.runWithClient(() async {
          await tester.pumpWidget(const TodoApp());
          appState.start();
          await settle(tester, 2500);
          await tester.tap(find.text('Settings').last);
          await settle(tester, 1000);
          await tester.tap(find.text('Sign in'));
          await settle(tester, 800);

          expect(find.text('Forgot password?'), findsOneWidget);
          await tester.enterText(
            find.widgetWithText(TextField, 'Email'),
            'me@example.com',
          );
          await tester.ensureVisible(find.text('Forgot password?'));
          await tester.tap(find.text('Forgot password?'));
          await settle(tester, 600);

          await tester.tap(find.text('Send link'));
          await settle(tester, 800);
          expect(server.bodies['POST /auth/forgot-password'], {
            'email': 'me@example.com',
            'lang': 'en',
          });
          expect(find.text('Check your email'), findsOneWidget);
          expect(tester.takeException(), isNull);
        }, server.client);
      },
    );

    testWidgets(
      'unconfirmed e-mail: row in Settings → resend with cooldown → gone after confirming',
      (tester) async {
        setup(tester);
        final server = FakeServer()..accountVerified = false;
        await http.runWithClient(() async {
          await tester.pumpWidget(const TodoApp());
          appState.start();
          await settle(tester, 2500);
          await appState.signIn(
            email: FakeServer.accountEmail,
            password: 'secret12',
          );
          await tester.tap(find.text('Settings').last);
          await settle(tester, 1500);

          final row = find.byKey(const ValueKey('verify-email-row'));
          expect(row, findsOneWidget);
          expect(find.text('Email not confirmed'), findsOneWidget);
          expect(find.text('Send again'), findsOneWidget);

          await tester.tap(row);
          await settle(tester, 800);
          expect(
            server.requests
                .where((r) => r == 'POST /auth/send-verification')
                .length,
            1,
          );
          expect(server.bodies['POST /auth/send-verification'], {'lang': 'en'});
          expect(
            find.textContaining('Confirmation email sent'),
            findsOneWidget,
          );
          expect(
            find.text('Link sent · check your inbox (and Spam)'),
            findsOneWidget,
          );
          expect(find.text('Send again'), findsNothing);

          // cooldown: a second tap does nothing
          await tester.tap(row);
          await settle(tester, 500);
          expect(
            server.requests
                .where((r) => r == 'POST /auth/send-verification')
                .length,
            1,
          );

          // the user taps the link on the website, then comes back to the app
          server.user = {...server.user, 'isVerified': true};
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.inactive,
          );
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.resumed,
          );
          await settle(tester, 1200);
          expect(appState.user!.isVerified, isTrue);
          expect(find.text('Email not confirmed'), findsNothing);
          expect(tester.takeException(), isNull);
          appState.stopTicker();
        }, server.client);
        await tester.pump(
          const Duration(seconds: 61),
        ); // let the cooldown timer fire before the test ends
      },
    );

    testWidgets('confirmed or unknown accounts never see the row', (
      tester,
    ) async {
      for (final v in [true, null]) {
        setup(tester);
        final server = FakeServer()..accountVerified = v;
        await http.runWithClient(() async {
          await tester.pumpWidget(const TodoApp());
          appState.start();
          await settle(tester, 2500);
          await appState.signIn(
            email: FakeServer.accountEmail,
            password: 'secret12',
          );
          await tester.tap(find.text('Settings').last);
          await settle(tester, 1500);
          expect(
            find.byKey(const ValueKey('verify-email-row')),
            findsNothing,
            reason: 'isVerified=$v',
          );
          appState.stopTicker();
        }, server.client);
        await tester.pumpWidget(const SizedBox());
      }
    });
  });
}

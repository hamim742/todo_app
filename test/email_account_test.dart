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
Widget _host({String email = ''}) => MaterialApp(
  theme: buildTheme(Brightness.light),
  home: Scaffold(
    body: Builder(
      builder: (context) => Center(
        child: TextButton(
          onPressed: () => showDialog<void>(
            context: context,
            builder: (_) => ForgotPasswordDialog(initialEmail: email),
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
    void tall(WidgetTester tester) {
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
      'unknown e-mail shows the no-account message and stays on the form',
      (tester) async {
        tall(tester);
        final server = FakeServer();
        await http.runWithClient(() async {
          await tester.pumpWidget(_host(email: 'nobody@example.com'));
          await tester.tap(find.text('open'));
          await settle(tester, 500);
          await tester.tap(find.text('Send code'));
          await settle(tester, 600);
          expect(
            find.text('No account found with this email.'),
            findsOneWidget,
          );
          expect(find.text('Forgot password?'), findsOneWidget);
          expect(find.text('Check your email'), findsNothing);
          expect(tester.takeException(), isNull);
        }, server.client);
      },
    );

    testWidgets('invalid e-mail is caught locally', (tester) async {
      tall(tester);
      final server = FakeServer();
      await http.runWithClient(() async {
        await tester.pumpWidget(_host());
        await tester.tap(find.text('open'));
        await settle(tester, 500);
        await tester.tap(find.text('Send code'));
        await settle(tester, 300);
        expect(find.text('Enter a valid email address'), findsOneWidget);
        expect(server.requests.where((r) => r.contains('forgot')), isEmpty);
      }, server.client);
    });

    Future<void> toCodeStep(WidgetTester tester) async {
      appState.start();
      await settle(tester, 2500);
      await tester.pumpWidget(_host(email: ' me@example.com '));
      await tester.tap(find.text('open'));
      await settle(tester, 500);
      await tester.tap(find.text('Send code'));
      await settle(tester, 600);
    }

    Future<void> toPasswordStep(WidgetTester tester) async {
      await toCodeStep(tester);
      await tester.enterText(
        find.byKey(const ValueKey('code-field')),
        FakeServer.otp,
      );
      await tester.tap(find.text('Verify'));
      await settle(tester, 500);
      expect(find.text('Code verified'), findsOneWidget);
      await settle(tester, 1500); // moves on by itself
    }

    testWidgets('three steps: wrong code, verified, mismatch, success', (
      tester,
    ) async {
      tall(tester);
      final server = FakeServer();
      await http.runWithClient(() async {
        await toCodeStep(tester);
        expect(server.bodies['POST /auth/forgot-password'], {
          'email': 'me@example.com',
          'lang': 'en',
        });
        expect(find.text('Check your email'), findsOneWidget);

        // resend is locked while the countdown runs, then unlocks
        TextButton resend() => tester.widget<TextButton>(
          find.byKey(const ValueKey('resend-code')),
        );
        expect(resend().onPressed, isNull);
        await tester.pump(const Duration(seconds: 61));
        expect(resend().onPressed, isNotNull);

        await tester.enterText(
          find.byKey(const ValueKey('code-field')),
          '000000',
        );
        await tester.tap(find.text('Verify'));
        await settle(tester, 600);
        expect(find.text('Incorrect code. 4 tries left.'), findsOneWidget);
        expect(find.byKey(const ValueKey('forgot-sent')), findsOneWidget);

        await tester.enterText(
          find.byKey(const ValueKey('code-field')),
          FakeServer.otp,
        );
        await tester.tap(find.text('Verify'));
        await settle(tester, 500);
        expect(find.text('Code verified'), findsOneWidget);
        expect(server.bodies['POST /auth/verify-reset-otp'], {
          'email': 'me@example.com',
          'otp': FakeServer.otp,
        });
        await settle(tester, 1500);
        expect(
          find.byKey(const ValueKey('forgot-password-step')),
          findsOneWidget,
        );

        await tester.enterText(
          find.byKey(const ValueKey('new-password')),
          'newpass1',
        );
        await tester.enterText(
          find.byKey(const ValueKey('confirm-password')),
          'different',
        );
        await tester.tap(find.text('Save'));
        await settle(tester, 400);
        expect(find.text('Passwords do not match'), findsOneWidget);
        expect(server.requests, isNot(contains('POST /auth/reset-password')));

        await tester.enterText(
          find.byKey(const ValueKey('confirm-password')),
          'newpass1',
        );
        await tester.tap(find.text('Save'));
        await settle(tester, 1500);
        expect(server.bodies['POST /auth/reset-password'], {
          'resetToken': 'reset-ticket',
          'password': 'newpass1',
          'lang': 'en',
        });
        expect(appState.isGuest, isFalse);
        expect(find.byType(ForgotPasswordDialog), findsNothing);
        expect(tester.takeException(), isNull);
        appState.stopTicker();
      }, server.client);
    });

    testWidgets('expired reset ticket sends the user back to the e-mail step', (
      tester,
    ) async {
      tall(tester);
      final server = FakeServer();
      await http.runWithClient(() async {
        await toPasswordStep(tester);
        server.resetTicketExpired = true;
        await tester.enterText(
          find.byKey(const ValueKey('new-password')),
          'newpass1',
        );
        await tester.enterText(
          find.byKey(const ValueKey('confirm-password')),
          'newpass1',
        );
        await tester.tap(find.text('Save'));
        await settle(tester, 800);
        expect(find.byKey(const ValueKey('forgot-form')), findsOneWidget);
        expect(
          find.text('Your reset session expired. Please start again.'),
          findsOneWidget,
        );
        expect(appState.isGuest, isTrue);
        expect(tester.takeException(), isNull);
        appState.stopTicker();
      }, server.client);
    });

    testWidgets('Bangla: every step fits at 320dp', (tester) async {
      tall(tester);
      tester.view.physicalSize = const Size(320, 700);
      appLang.value = AppLang.bn;
      addTearDown(() => appLang.value = AppLang.en);
      final server = FakeServer();
      await http.runWithClient(() async {
        appState.start();
        await settle(tester, 2500);
        await tester.pumpWidget(_host(email: 'me@example.com'));
        await tester.tap(find.text('open'));
        await settle(tester, 500);
        await tester.tap(find.text('কোড পাঠান'));
        await settle(tester, 600);
        expect(find.byKey(const ValueKey('forgot-sent')), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.enterText(
          find.byKey(const ValueKey('code-field')),
          '000000',
        );
        await tester.tap(find.text('ভেরিফাই করুন'));
        await settle(tester, 600);
        expect(find.textContaining('কোডটি ভুল'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.enterText(
          find.byKey(const ValueKey('code-field')),
          FakeServer.otp,
        );
        await tester.tap(find.text('ভেরিফাই করুন'));
        await settle(tester, 500);
        expect(find.text('কোড ঠিক আছে'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await settle(tester, 1500);
        await tester.enterText(
          find.byKey(const ValueKey('new-password')),
          'newpass1',
        );
        await tester.enterText(
          find.byKey(const ValueKey('confirm-password')),
          'x',
        );
        await tester.tap(find.text('সংরক্ষণ'));
        await settle(tester, 400);
        expect(find.text('পাসওয়ার্ড দুটি মিলছে না'), findsOneWidget);
        expect(tester.takeException(), isNull);
        appState.stopTicker();
      }, server.client);
    });

    testWidgets('Bangla: no-account message and no overflow at 320dp', (
      tester,
    ) async {
      appLang.value = AppLang.bn;
      addTearDown(() => appLang.value = AppLang.en);
      tester.view.physicalSize = const Size(320, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final server = FakeServer();
      await http.runWithClient(() async {
        await tester.pumpWidget(_host(email: 'nobody@example.com'));
        await tester.tap(find.text('open'));
        await settle(tester, 500);
        expect(find.text('পাসওয়ার্ড ভুলে গেছেন?'), findsOneWidget);
        await tester.tap(find.text('কোড পাঠান'));
        await settle(tester, 600);
        expect(find.text('এই ইমেইলে কোনো অ্যাকাউন্ট নেই।'), findsOneWidget);
        await tester.enterText(find.byType(TextField), 'me@example.com');
        await tester.tap(find.text('কোড পাঠান'));
        await settle(tester, 600);
        expect(find.text('ইমেইল দেখুন'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }, server.client);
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

          await tester.tap(find.text('Send code'));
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
      'unconfirmed e-mail: row in Settings → code dialog → gone after confirming',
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
            find.byKey(const ValueKey('verify-email-dialog')),
            findsOneWidget,
          );

          await tester.enterText(
            find.byKey(const ValueKey('code-field')),
            '111111',
          );
          await tester.tap(find.text('Verify').last);
          await settle(tester, 600);
          expect(find.text('Incorrect code. 4 tries left.'), findsOneWidget);

          await tester.enterText(
            find.byKey(const ValueKey('code-field')),
            FakeServer.otp,
          );
          await tester.tap(find.text('Verify').last);
          await settle(tester, 1500);
          expect(server.bodies['POST /auth/verify-email'], {
            'otp': FakeServer.otp,
          });
          expect(appState.user!.isVerified, isTrue);
          expect(find.text('Email not confirmed'), findsNothing);
          expect(tester.takeException(), isNull);
          appState.stopTicker();
        }, server.client);
        await tester.pump(const Duration(seconds: 61));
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

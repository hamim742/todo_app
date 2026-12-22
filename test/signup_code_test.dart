import 'package:app/l10n/lang.dart';
import 'package:app/main.dart';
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

Future<void> _toCodeStep(WidgetTester tester) async {
  await tester.pumpWidget(const TodoApp());
  appState.start();
  await settle(tester, 2500);
  await tester.tap(find.text('Settings').last);
  await settle(tester, 800);
  await tester.tap(find.text('Create account'));
  await settle(tester, 800);
}

void main() {
  void setup(WidgetTester tester, {Size size = const Size(412, 1000)}) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    appState.resetForTest();
    addTearDown(() {
      appState.resetForTest();
      tester.view.reset();
    });
    SharedPreferences.setMockInitialValues({'notifAsked': true});
  }

  Future<void> fillAndSubmit(WidgetTester tester, {bool bn = false}) async {
    await tester.enterText(
      find.widgetWithText(TextField, bn ? 'নাম' : 'Name'),
      'Hamim',
    );
    await tester.enterText(
      find.widgetWithText(TextField, bn ? 'ইমেইল' : 'Email'),
      'hamim@example.com',
    );
    await tester.enterText(
      find.widgetWithText(TextField, bn ? 'পাসওয়ার্ড' : 'Password'),
      'secret12',
    );
    await tester.tap(find.byType(Checkbox));
    await settle(tester, 200);
    final btn = find.text(bn ? 'অ্যাকাউন্ট খুলুন' : 'Create account').last;
    await tester.ensureVisible(btn);
    await tester.tap(btn);
    await settle(tester, 1000);
  }

  testWidgets('code step: wrong code error, resend countdown, success', (
    tester,
  ) async {
    setup(tester);
    final server = FakeServer()..addTask('Keep me');
    await http.runWithClient(() async {
      await _toCodeStep(tester);
      await fillAndSubmit(tester);
      expect(find.byKey(const ValueKey('signup-code-step')), findsOneWidget);
      expect(
        find.textContaining('We sent a 6-digit code to hamim@example.com'),
        findsOneWidget,
      );
      expect(server.bodies['POST /auth/upgrade']!['lang'], 'en');

      // digits only, max 6
      final field = find.byKey(const ValueKey('code-field'));
      await tester.enterText(field, '98ab76543210');
      expect(tester.widget<TextField>(field).controller!.text, '987654');

      // resend locked, then unlocked after the countdown
      TextButton resend() =>
          tester.widget<TextButton>(find.byKey(const ValueKey('resend-code')));
      expect(resend().onPressed, isNull);
      expect(find.textContaining('Resend code in'), findsOneWidget);
      await tester.pump(const Duration(seconds: 61));
      expect(resend().onPressed, isNotNull);
      await tester.tap(find.byKey(const ValueKey('resend-code')));
      await settle(tester, 400);
      expect(server.requests, contains('POST /auth/resend-signup-otp'));
      expect(resend().onPressed, isNull, reason: 'countdown restarts');

      // the resend emptied the boxes; a wrong code
      expect(tester.widget<TextField>(field).controller!.text, '');
      await tester.enterText(field, '987654');
      await tester.tap(find.byKey(const ValueKey('verify-code')));
      await settle(tester, 600);
      expect(find.text('Incorrect code. 4 tries left.'), findsOneWidget);
      expect(appState.isGuest, isTrue);

      // right code
      await tester.enterText(field, FakeServer.otp);
      await tester.tap(find.byKey(const ValueKey('verify-code')));
      await settle(tester, 2500);
      expect(appState.isGuest, isFalse);
      expect(appState.tasks.length, 1);
      expect(find.byKey(const ValueKey('signup-code-step')), findsNothing);
      expect(tester.takeException(), isNull);
      appState.stopTicker();
    }, server.client);
  });

  /// Types like a keyboard does: each key sends the whole new value (old text + the digit).
  Future<void> typeDigits(WidgetTester tester, String digits) async {
    final field = find.byKey(const ValueKey('code-field'));
    for (final d in digits.split('')) {
      final now = tester.widget<TextField>(field).controller!.text + d;
      tester.testTextInput.updateEditingValue(
        TextEditingValue(
          text: now,
          selection: TextSelection.collapsed(offset: now.length),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  testWidgets(
    'a wrong code clears the boxes: typing again sends the new code',
    (tester) async {
      setup(tester);
      final server = FakeServer();
      await http.runWithClient(() async {
        await _toCodeStep(tester);
        await fillAndSubmit(tester);
        final field = find.byKey(const ValueKey('code-field'));
        await tester.showKeyboard(field);
        await typeDigits(tester, '111111');
        await tester.tap(find.byKey(const ValueKey('verify-code')));
        await settle(tester, 600);
        expect(find.text('Incorrect code. 4 tries left.'), findsOneWidget);
        expect(server.bodies['POST /auth/verify-signup']!['otp'], '111111');
        // boxes are empty and the cursor is back in the first one
        expect(tester.widget<TextField>(field).controller!.text, '');
        expect(tester.widget<TextField>(field).focusNode!.hasFocus, isTrue);
        await typeDigits(tester, FakeServer.otp);
        expect(tester.widget<TextField>(field).controller!.text, '123456');
        await tester.tap(find.byKey(const ValueKey('verify-code')));
        await settle(tester, 2500);
        expect(server.bodies['POST /auth/verify-signup']!['otp'], '123456');
        expect(appState.isGuest, isFalse);
        expect(tester.takeException(), isNull);
        appState.stopTicker();
      }, server.client);
    },
  );

  testWidgets('resend clears the boxes and says a new code was sent', (
    tester,
  ) async {
    setup(tester);
    final server = FakeServer();
    await http.runWithClient(() async {
      await _toCodeStep(tester);
      await fillAndSubmit(tester);
      final field = find.byKey(const ValueKey('code-field'));
      await tester.showKeyboard(field);
      await typeDigits(tester, '4444');
      await tester.pump(const Duration(seconds: 61));
      await tester.tap(find.byKey(const ValueKey('resend-code')));
      await settle(tester, 400);
      expect(find.text('A new code was sent'), findsOneWidget);
      expect(tester.widget<TextField>(field).controller!.text, '');
      expect(tester.widget<TextField>(field).focusNode!.hasFocus, isTrue);
      await typeDigits(tester, '123456');
      expect(tester.widget<TextField>(field).controller!.text, '123456');
      await tester.pump(const Duration(seconds: 61));
      appState.stopTicker();
    }, server.client);
  });

  testWidgets('Change email goes back to the form', (tester) async {
    setup(tester);
    final server = FakeServer();
    await http.runWithClient(() async {
      await _toCodeStep(tester);
      await fillAndSubmit(tester);
      await tester.tap(find.byKey(const ValueKey('change-email')));
      await settle(tester, 400);
      expect(find.byKey(const ValueKey('signup-code-step')), findsNothing);
      expect(find.widgetWithText(TextField, 'Email'), findsOneWidget);
      await tester.pump(const Duration(seconds: 61));
      appState.stopTicker();
    }, server.client);
  });

  testWidgets('Bangla code step does not overflow at 320dp', (tester) async {
    setup(tester, size: const Size(320, 700));
    appLang.value = AppLang.bn;
    addTearDown(() => appLang.value = AppLang.en);
    final server = FakeServer();
    await http.runWithClient(() async {
      await tester.pumpWidget(const TodoApp());
      appState.start();
      await settle(tester, 2500);
      await tester.tap(find.text('সেটিংস').last);
      await settle(tester, 800);
      await tester.tap(find.text('অ্যাকাউন্ট খুলুন'));
      await settle(tester, 800);
      await fillAndSubmit(tester, bn: true);
      expect(find.byKey(const ValueKey('signup-code-step')), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('code-field')),
        '000000',
      );
      await tester.tap(find.byKey(const ValueKey('verify-code')));
      await settle(tester, 600);
      expect(find.textContaining('কোডটি ভুল'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 61));
      appState.stopTicker();
    }, server.client);
  });
}

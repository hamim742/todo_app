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

void main() {
  testWidgets(
    'guest -> create account in the sheet -> signed in -> sign out -> guest again',
    (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        appState.stopTicker();
        tester.view.reset();
      });
      SharedPreferences.setMockInitialValues({'notifAsked': true});
      final server = FakeServer()..addTask('Water the plants');

      await http.runWithClient(() async {
        await tester.pumpWidget(const TodoApp());
        appState.start();
        await settle(tester, 2500);
        expect(find.text('Water the plants'), findsWidgets);

        // Settings tab shows the guest explainer
        await tester.tap(find.text('Settings').last);
        await settle(tester, 800);
        expect(
          find.text("You're using Gochano Life as a guest"),
          findsOneWidget,
        );
        expect(find.text('Sign in'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // inline validation first
        await tester.tap(find.text('Create account'));
        await settle(tester, 700);
        await tester.ensureVisible(find.text('Create account').last);
        await tester.tap(find.text('Create account').last);
        await settle(tester, 400);
        expect(find.text('Enter your name'), findsOneWidget);
        expect(find.text('Enter a valid email address'), findsOneWidget);
        expect(find.text('At least 6 characters'), findsOneWidget);
        expect(
          find.textContaining('Please accept the Terms of Service'),
          findsOneWidget,
          reason: 'consent is required',
        );
        await tester.tap(find.byType(Checkbox));
        await settle(tester, 300);
        expect(
          find.textContaining('Please accept the Terms of Service'),
          findsNothing,
        );

        // a server error is shown in the sheet
        await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Hamim');
        await tester.enterText(
          find.widgetWithText(TextField, 'Email'),
          'taken@example.com',
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Password'),
          'secret12',
        );
        await tester.ensureVisible(find.text('Create account').last);
        await tester.tap(find.text('Create account').last);
        await settle(tester, 800);
        expect(find.textContaining('already exists'), findsOneWidget);

        // success
        await tester.enterText(
          find.widgetWithText(TextField, 'Email'),
          'hamim@example.com',
        );
        await tester.ensureVisible(find.text('Create account').last);
        await tester.tap(find.text('Create account').last);
        await settle(tester, 1500);
        expect(
          server.bodies['POST /auth/upgrade']!['email'],
          'hamim@example.com',
        );
        // the code step opens in the same sheet; the account exists only after the right code
        expect(find.byKey(const ValueKey('signup-code-step')), findsOneWidget);
        expect(appState.isGuest, isTrue);
        await tester.enterText(
          find.byKey(const ValueKey('code-field')),
          FakeServer.otp,
        );
        await tester.tap(find.byKey(const ValueKey('verify-code')));
        await settle(tester, 2500);
        expect(find.text('Hamim'), findsWidgets);
        expect(find.text('hamim@example.com'), findsOneWidget);
        expect(find.text("You're using Gochano Life as a guest"), findsNothing);
        expect(appState.isGuest, isFalse);
        expect(appState.tasks.length, 1, reason: 'tasks stay after upgrade');
        expect(tester.takeException(), isNull);

        // sign out (confirm dialog) -> fresh guest, lists reset
        await tester.ensureVisible(find.text('Sign out'));
        await tester.tap(find.text('Sign out'));
        await settle(tester, 600);
        await tester.tap(find.text('Sign out').last);
        await settle(tester, 2500);
        // the page keeps its scroll position after signing out: go back to the top
        await tester.drag(find.byType(Scrollable).first, const Offset(0, 3000));
        await settle(tester, 600);
        expect(
          find.text("You're using Gochano Life as a guest"),
          findsOneWidget,
        );
        expect(find.text('hamim@example.com'), findsNothing);
        expect(appState.isGuest, isTrue);
        expect(appState.tasks, isEmpty);
        expect(tester.takeException(), isNull);
      }, server.client);
    },
  );
}

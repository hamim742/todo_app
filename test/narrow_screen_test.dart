import 'package:app/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_backend.dart';

void main() {
  for (final dark in [false, true]) {
    testWidgets(
      '360dp phone, ${dark ? 'dark' : 'light'}: every tab incl. Settings renders without overflow',
      (tester) async {
        tester.view.physicalSize = const Size(360, 740);
        tester.view.devicePixelRatio = 1;
        addTearDown(() {
          appState.stopTicker();
          tester.view.reset();
        });
        SharedPreferences.setMockInitialValues({
          'notifAsked': true,
          'themeMode': dark ? 'dark' : 'light',
        });
        await appState.loadSettings();
        final server = FakeServer()
          ..addTask('Water the plants')
          ..addTask(
            'Submit the quarterly report to the finance team',
            due: DateTime.now().add(const Duration(days: 1, hours: 3)),
          )
          ..addTask(
            'Old thing',
            due: DateTime.now().subtract(const Duration(days: 2)),
          );

        await http.runWithClient(() async {
          await tester.pumpWidget(const TodoApp());
          appState.start();
          for (var i = 0; i < 25; i++) {
            await tester.pump(const Duration(milliseconds: 100));
          }
          for (final label in [
            'Next',
            'Ibadat',
            'Goals',
            'Settings',
            'Today',
          ]) {
            await tester.tap(find.text(label).last);
            for (var i = 0; i < 8; i++) {
              await tester.pump(const Duration(milliseconds: 100));
            }
            expect(tester.takeException(), isNull, reason: 'tab $label');
          }

          // "Completed" is a page now, opened from Today's app bar
          await tester.tap(find.byKey(const ValueKey('open-completed')));
          for (var i = 0; i < 8; i++) {
            await tester.pump(const Duration(milliseconds: 100));
          }
          expect(tester.takeException(), isNull, reason: 'completed page');
          await tester.binding.handlePopRoute(); // system back
          for (var i = 0; i < 8; i++) {
            await tester.pump(const Duration(milliseconds: 100));
          }
          // signed-in layout of the Settings tab too
          await appState.signIn(
            email: FakeServer.accountEmail,
            password: 'secret12',
          );
          await tester.tap(find.text('Settings').last);
          for (var i = 0; i < 10; i++) {
            await tester.pump(const Duration(milliseconds: 100));
          }
          expect(find.text('Hamim'), findsWidgets);
          expect(tester.takeException(), isNull);
        }, server.client);
      },
    );
  }
}

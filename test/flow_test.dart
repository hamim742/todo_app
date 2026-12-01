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
    'add, complete, edit, delete, switch tabs without framework errors',
    (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        appState.stopTicker();
        tester.view.reset();
      });
      SharedPreferences.setMockInitialValues({'notifAsked': true});
      final server = FakeServer();
      await http.runWithClient(() async {
        await tester.pumpWidget(const TodoApp());
        appState.start();
        await settle(tester, 2500);
        expect(find.text('New task'), findsOneWidget);

        // add
        await tester.tap(find.text('New task'));
        await settle(tester);
        tester.view.viewInsets = const FakeViewPadding(bottom: 320);
        await settle(tester, 400);
        await tester.enterText(find.byType(TextField).first, 'Buy milk');
        await settle(tester, 300);
        await tester.ensureVisible(find.text('Save task'));
        await tester.tap(find.text('Save task'));
        tester.view.viewInsets =
            FakeViewPadding.zero; // keyboard hides as the sheet closes
        await settle(tester, 2500);
        expect(find.text('Buy milk'), findsWidgets);
        expect(tester.takeException(), isNull);

        // complete
        // (late in the evening the default "+1 hour" lands on tomorrow, where the check is locked)
        final check = find.byIcon(Icons.radio_button_unchecked_rounded);
        if (check.evaluate().isNotEmpty) {
          await tester.tap(check.first, warnIfMissed: false);
          await settle(tester, 1500);
        }
        expect(tester.takeException(), isNull);

        // tabs
        for (final label in [
          'Next',
          'Missed',
          'Done',
          'Goals',
          'Settings',
          'Today',
        ]) {
          await tester.tap(find.text(label).last);
          await settle(tester, 800);
          expect(tester.takeException(), isNull, reason: 'switching to $label');
        }

        // edit
        await tester.tap(find.text('Buy milk').first);
        await settle(tester);
        await tester.enterText(find.byType(TextField).first, 'Buy oat milk');
        await tester.ensureVisible(find.text('Save changes'));
        await tester.tap(find.text('Save changes'));
        await settle(tester, 2000);
        expect(tester.takeException(), isNull);
        expect(find.text('Buy oat milk'), findsWidgets);

        // swipe to delete
        await tester.drag(
          find.text('Buy oat milk').first,
          const Offset(-600, 0),
        );
        await settle(tester, 1000);
        expect(tester.takeException(), isNull);
        await settle(tester, 5000);
        expect(tester.takeException(), isNull);
      }, server.client);
    },
  );
}

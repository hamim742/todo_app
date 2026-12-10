import 'package:app/l10n/lang.dart';
import 'package:app/main.dart';
import 'package:app/services/weekly_nudge.dart';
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
  group('planning the Friday nudge', () {
    test('the next two Fridays at 8 PM', () {
      final now = DateTime(2026, 12, 10, 9); // Thursday
      final n = planWeeklyNudges(now: now, enabled: true, hasTasks: true);
      expect(n.map((x) => x.at), [
        DateTime(2026, 12, 11, 20),
        DateTime(2026, 12, 18, 20),
      ]);
      expect(n.map((x) => x.id).toSet().length, 2);
      expect(
        n.every((x) => x.id >= kWeeklyReportIdBase && x.id < 2147483000),
        isTrue,
      );
      expect(n.first.title, contains('weekly report'));
    });

    test('on a Friday before 8 PM it is today; after 8 PM next week', () {
      final before = planWeeklyNudges(
        now: DateTime(2026, 12, 11, 19, 59),
        enabled: true,
        hasTasks: true,
      );
      expect(before.first.at, DateTime(2026, 12, 11, 20));
      final after = planWeeklyNudges(
        now: DateTime(2026, 12, 11, 20, 0),
        enabled: true,
        hasTasks: true,
      );
      expect(after.first.at, DateTime(2026, 12, 18, 20));
    });

    test('nothing when switched off, or before there is any task', () {
      final now = DateTime(2026, 12, 10, 9);
      expect(
        planWeeklyNudges(now: now, enabled: false, hasTasks: true),
        isEmpty,
      );
      expect(
        planWeeklyNudges(now: now, enabled: true, hasTasks: false),
        isEmpty,
      );
    });

    test('Bangla wording, and only a plain tap counts', () {
      appLang.value = AppLang.bn;
      addTearDown(() => appLang.value = AppLang.en);
      final n = planWeeklyNudges(
        now: DateTime(2026, 12, 10),
        enabled: true,
        hasTasks: true,
      );
      expect(n.first.title, '🎉 আপনার সপ্তাহের রিপোর্ট তৈরি');
      expect(isWeeklyReportTap(payload: kWeeklyReportPayload), isTrue);
      expect(
        isWeeklyReportTap(payload: kWeeklyReportPayload, actionId: 'done'),
        isFalse,
      );
      expect(isWeeklyReportTap(payload: 'plan:tomorrow'), isFalse);
    });
  });

  group('settings', () {
    testWidgets('Settings → Planning: switch the Friday report off and on', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(412, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        appState.stopTicker();
        tester.view.reset();
      });
      SharedPreferences.setMockInitialValues({'notifAsked': true});
      await appState.loadSettings();
      await appState.setWeeklyReportEnabled(
        true,
      ); // the prefs instance outlives a test
      final server = FakeServer();
      await http.runWithClient(() async {
        await tester.pumpWidget(const TodoApp());
        appState.start();
        await settle(tester, 2500);
        appState.tabRequest.value = 3;
        await settle(tester, 800);
        await tester.dragUntilVisible(
          find.byKey(const ValueKey('weekly-report-toggle')),
          find.byType(Scrollable).first,
          const Offset(0, -300),
        );
        await tester.ensureVisible(
          find.byKey(const ValueKey('weekly-report-toggle')),
        );
        await settle(tester, 300);
        expect(find.text('Weekly report on Fridays'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('weekly-report-toggle')));
        await settle(tester, 300);
        expect(appState.weeklyReportEnabled, isFalse);
        await tester.tap(find.byKey(const ValueKey('weekly-report-toggle')));
        await settle(tester, 300);
        expect(appState.weeklyReportEnabled, isTrue);
        expect(tester.takeException(), isNull);
      }, () => server.client());
    });
  });
}

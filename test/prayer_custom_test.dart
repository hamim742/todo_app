import 'package:app/l10n/lang.dart';
import 'package:app/main.dart';
import 'package:app/utils/prayer_anchor.dart';
import 'package:app/utils/prayer_times.dart';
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
  final dhaka = districtById('dhaka');
  final day = DateTime(2026, 12, 3);

  group('the user’s prayer times', () {
    test('move by minutes, or a fixed clock time', () {
      final calc = prayerTimes(day, dhaka)[Prayer.dhuhr];
      final moved = const PrayerCustom().withAdjust(
        Prayer.dhuhr,
        const PrayerAdjust(offset: 10),
      );
      expect(
        prayerStartFor(day, Prayer.dhuhr, dhaka, moved),
        calc.add(const Duration(minutes: 10)),
      );
      final fixed = const PrayerCustom().withAdjust(
        Prayer.dhuhr,
        const PrayerAdjust(fixed: 13 * 60 + 30),
      );
      expect(
        prayerStartFor(day, Prayer.dhuhr, dhaka, fixed),
        DateTime(2026, 12, 3, 13, 30),
      );
      // other prayers untouched
      expect(
        prayerStartFor(day, Prayer.asr, dhaka, fixed),
        prayerTimes(day, dhaka)[Prayer.asr],
      );
    });

    test('"before / after" follows the chosen gap; after Maghrib is at most 20 minutes', () {
      const c = PrayerCustom(gap: 15);
      expect(anchorOffsetMinutes(Prayer.asr, AnchorWhen.before, c), -15);
      expect(anchorOffsetMinutes(Prayer.asr, AnchorWhen.after, c), 15);
      expect(anchorOffsetMinutes(Prayer.maghrib, AnchorWhen.after, c), 15);
      const wide = PrayerCustom(gap: 45);
      expect(anchorOffsetMinutes(Prayer.maghrib, AnchorWhen.after, wide), 20);
      expect(anchorOffsetMinutes(Prayer.isha, AnchorWhen.after, wide), 45);
      expect(
        const PrayerAnchor(Prayer.asr, AnchorWhen.after).timeOn(day, dhaka, c),
        prayerTimes(day, dhaka)[Prayer.asr].add(const Duration(minutes: 15)),
      );
    });

    test('saved and read back; defaults and junk are dropped', () {
      final c = const PrayerCustom(gap: 20)
          .withAdjust(Prayer.fajr, const PrayerAdjust(offset: -5))
          .withAdjust(Prayer.isha, const PrayerAdjust(fixed: 20 * 60))
          .withAdjust(Prayer.asr, const PrayerAdjust(offset: 3))
          .withAdjust(
            Prayer.asr,
            const PrayerAdjust(),
          ); // back to default → removed
      expect(c.adjust.keys, unorderedEquals([Prayer.fajr, Prayer.isha]));
      expect(PrayerCustom.fromJson(c.toJson()), c);
      expect(
        PrayerCustom.fromJson({
          'gap': 7,
          'fajr': {'offset': 500},
          'isha': {'fixed': -3},
        }),
        PrayerCustom(adjust: {Prayer.fajr: const PrayerAdjust(offset: 60)}),
      );
      expect(PrayerCustom.fromJson('nonsense'), PrayerCustom.none);
    });

    test('Bangla wording: Dhuhr is দুপুর and Maghrib / Iftar সন্ধ্যা, whatever the clock says', () {
      appLang.value = AppLang.bn;
      addTearDown(() => appLang.value = AppLang.en);
      expect(
        prayerTimeLabel(Prayer.dhuhr, DateTime(2026, 12, 10, 11, 56)),
        'দুপুর ১১:৫৬',
      );
      expect(
        prayerTimeLabel(Prayer.maghrib, DateTime(2026, 12, 10, 17, 14)),
        'সন্ধ্যা ৫:১৪',
      );
      expect(iftarTimeLabel(DateTime(2026, 3, 1, 17, 58)), 'সন্ধ্যা ৫:৫৮');
      expect(
        prayerTimeLabel(Prayer.asr, DateTime(2026, 12, 10, 15, 38)),
        'বিকাল ৩:৩৮',
      );
      expect(
        prayerTimeLabel(Prayer.fajr, DateTime(2026, 12, 10, 5, 9)),
        'ভোর ৫:০৯',
      );
      expect(
        prayerTimeLabel(Prayer.isha, DateTime(2026, 12, 10, 18, 34)),
        'সন্ধ্যা ৬:৩৪',
      );
    });
  });

  group('Prayer times screen', () {
    Future<FakeServer> boot(WidgetTester tester) async {
      tester.view.physicalSize = const Size(412, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        appState.stopTicker();
        tester.view.reset();
      });
      SharedPreferences.setMockInitialValues({'notifAsked': true});
      await appState.loadSettings();
      await appState.setPrayerCustom(
        PrayerCustom.none,
      ); // the prefs instance outlives a test
      return FakeServer();
    }

    Future<void> openScreen(WidgetTester tester) async {
      await tester.pumpWidget(const TodoApp());
      appState.start();
      await settle(tester, 2500);
      appState.tabRequest.value = 3;
      await settle(tester, 800);
      await tester.dragUntilVisible(
        find.byKey(const ValueKey('prayer-row')),
        find.byType(Scrollable).first,
        const Offset(0, -300),
      );
      await tester.ensureVisible(find.byKey(const ValueKey('prayer-row')));
      await settle(tester, 300);
      await tester.tap(find.byKey(const ValueKey('prayer-row')));
      await settle(tester, 1200);
    }

    testWidgets(
      'move Dhuhr by 10 minutes: shown, saved, and "after Dhuhr" tasks follow',
      (tester) async {
        final server = await boot(tester);
        final now = DateTime.now();
        final d2 = DateTime(now.year, now.month, now.day + 2);
        const a = PrayerAnchor(Prayer.dhuhr, AnchorWhen.after);
        final t = server.addTask(
          'call',
          due: a.timeOn(d2, dhaka, PrayerCustom.none),
        );
        t['anchor'] = 'dhuhr:after';
        await http.runWithClient(() async {
          await openScreen(tester);
          await tester.tap(find.byKey(const ValueKey('prayer-dhuhr')));
          await settle(tester, 800);
          await tester.tap(find.byKey(const ValueKey('adjust-+5')));
          await tester.tap(find.byKey(const ValueKey('adjust-+5')));
          await settle(tester, 200);
          expect(find.text('+10 min'), findsOneWidget);
          await tester.tap(find.byKey(const ValueKey('adjust-save')));
          await settle(tester, 1500);

          expect(appState.prayerCustom.of(Prayer.dhuhr).offset, 10);
          expect(
            find.text('+10 min'),
            findsNWidgets(1),
          ); // the tag under Dhuhr (the sheet is closed)
          final moved = server.tasks.singleWhere((x) => x['title'] == 'call');
          expect(
            DateTime.parse(moved['dueAt'] as String).toLocal(),
            a
                .timeOn(d2, dhaka, PrayerCustom.none)
                .add(const Duration(minutes: 10)),
          );
          expect(moved['anchor'], 'dhuhr:after');

          // back to the calculated times
          await tester.ensureVisible(
            find.byKey(const ValueKey('prayer-reset')),
          );
          await tester.tap(find.byKey(const ValueKey('prayer-reset')));
          await settle(tester, 800);
          expect(appState.prayerCustom.adjust, isEmpty);
          expect(tester.takeException(), isNull);
        }, () => server.client());
      },
    );

    testWidgets('a fixed time (the mosque’s jamaat)', (tester) async {
      final server = await boot(tester);
      await http.runWithClient(() async {
        await openScreen(tester);
        await tester.tap(find.byKey(const ValueKey('prayer-asr')));
        await settle(tester, 800);
        await tester.tap(find.text('Fixed time'));
        await settle(tester, 300);
        await tester.tap(find.byKey(const ValueKey('adjust-pick-time')));
        await settle(tester, 800);
        await tester.tap(find.byKey(const ValueKey('time-done')));
        await settle(tester, 500);
        await tester.tap(find.byKey(const ValueKey('adjust-save')));
        await settle(tester, 800);
        expect(appState.prayerCustom.of(Prayer.asr).fixed, isNotNull);
        expect(find.text('Your time'), findsOneWidget);
      }, () => server.client());
    });

    testWidgets('the "before / after" gap', (tester) async {
      final server = await boot(tester);
      await http.runWithClient(() async {
        await openScreen(tester);
        await tester.ensureVisible(find.byKey(const ValueKey('prayer-gap')));
        await tester.tap(find.byKey(const ValueKey('prayer-gap')));
        await settle(tester, 800);
        await tester.tap(find.text('15 minutes').last);
        await settle(tester, 800);
        expect(appState.prayerCustom.gap, 15);
        expect(find.text('15 min'), findsOneWidget);
        await appState.setPrayerCustom(PrayerCustom.none);
      }, () => server.client());
    });
  });
}

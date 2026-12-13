import 'package:app/l10n/lang.dart';
import 'package:app/main.dart';
import 'package:app/screens/prayer_times_screen.dart';
import 'package:app/services/notification_service.dart';
import 'package:app/state/app_state.dart';
import 'package:app/services/planning.dart';
import 'package:app/utils/prayer_alarms.dart';
import 'package:app/utils/prayer_anchor.dart';
import 'package:app/utils/prayer_times.dart';
import 'package:app/utils/ramadan.dart';
import 'package:app/services/weekly_nudge.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final dhaka = districtById('dhaka');
  // Thursday 10 Dec 2026, 6:00 AM
  final now = DateTime(2026, 12, 10, 6);
  const all = {...Prayer.values};

  group('planPrayerAlarms', () {
    test('nothing when no prayer is switched on', () {
      expect(
        planPrayerAlarms(
          now: now,
          district: dhaka,
          custom: PrayerCustom.none,
          enabled: const {},
        ),
        isEmpty,
      );
    });

    test('only the enabled prayers, at the prayer time, for 7 days', () {
      final plan = planPrayerAlarms(
        now: now,
        district: dhaka,
        custom: PrayerCustom.none,
        enabled: {Prayer.asr},
      );
      expect(plan.length, 7);
      expect(plan.every((a) => a.prayer == Prayer.asr), isTrue);
      expect(
        plan.first.at,
        prayerTimes(DateTime(2026, 12, 10), dhaka)[Prayer.asr],
      );
      expect(
        planPrayerAlarms(
          now: now,
          district: dhaka,
          custom: PrayerCustom.none,
          enabled: all,
        ).length,
        // today's Fajr (5:xx) is already past at 6:00
        7 * 5 - 1,
      );
    });

    test('lead minutes move the alarm earlier and change the wording', () {
      final at0 = planPrayerAlarms(
        now: now,
        district: dhaka,
        custom: PrayerCustom.none,
        enabled: {Prayer.isha},
      ).first;
      final at10 = planPrayerAlarms(
        now: now,
        district: dhaka,
        custom: PrayerCustom.none,
        enabled: {Prayer.isha},
        leadMinutes: 10,
      ).first;
      expect(at0.at.difference(at10.at), const Duration(minutes: 10));
      expect(at0.title, '🕌 Time for Isha');
      expect(at10.title, '🕌 Isha in 10 min');
      expect(at0.body, contains('Dhaka'));
    });

    test('Bangla wording', () {
      appLang.value = AppLang.bn;
      addTearDown(() => appLang.value = AppLang.en);
      final a = planPrayerAlarms(
        now: now,
        district: dhaka,
        custom: PrayerCustom.none,
        enabled: {Prayer.asr},
        leadMinutes: 5,
      ).first;
      expect(a.title, '🕌 আসরের আর ৫ মিনিট');
      expect(
        planPrayerAlarms(
          now: now,
          district: dhaka,
          custom: PrayerCustom.none,
          enabled: {Prayer.asr},
        ).first.title,
        '🕌 আসরের সময় হয়েছে',
      );
    });

    test('the user’s fixed time and offset are respected', () {
      final custom = const PrayerCustom()
          .withAdjust(Prayer.asr, const PrayerAdjust(fixed: 16 * 60 + 5))
          .withAdjust(Prayer.isha, const PrayerAdjust(offset: 7));
      final plan = planPrayerAlarms(
        now: now,
        district: dhaka,
        custom: custom,
        enabled: {Prayer.asr, Prayer.isha},
      );
      expect(
        plan.firstWhere((a) => a.prayer == Prayer.asr).at,
        DateTime(2026, 12, 10, 16, 5),
      );
      expect(
        plan.firstWhere((a) => a.prayer == Prayer.isha).at,
        prayerTimes(
          DateTime(2026, 12, 10),
          dhaka,
        )[Prayer.isha].add(const Duration(minutes: 7)),
      );
    });

    test('Friday’s Dhuhr is Jumu’ah', () {
      final plan = planPrayerAlarms(
        now: now,
        district: dhaka,
        custom: PrayerCustom.none,
        enabled: {Prayer.dhuhr},
      );
      final fri = plan.firstWhere((a) => a.at.weekday == DateTime.friday);
      expect(fri.title, '🕌 Time for Jumu’ah');
      expect(
        plan.firstWhere((a) => a.at.weekday == DateTime.thursday).title,
        '🕌 Time for Dhuhr',
      );
    });

    test('moments already past are skipped', () {
      final late = DateTime(2026, 12, 10, 23);
      final plan = planPrayerAlarms(
        now: late,
        district: dhaka,
        custom: PrayerCustom.none,
        enabled: all,
      );
      expect(plan.every((a) => a.at.isAfter(late)), isTrue);
      expect(plan.first.at.day, 11);
    });

    test('ids are unique and sit in their own range', () {
      final plan = planPrayerAlarms(
        now: now,
        district: dhaka,
        custom: PrayerCustom.none,
        enabled: all,
        days: 30,
      );
      expect(plan.map((a) => a.id).toSet().length, plan.length);
      for (final a in plan) {
        expect(a.id, inInclusiveRange(kPrayerAlarmIdBase, kPrayerAlarmIdEnd));
      }
    });
  });

  test('the prayer-alarm id range is disjoint from every other range', () {
    // planning: base + 50000 * 2; Ramadan: base + 50000 * 2; weekly: base + 50000
    expect(kPrayerAlarmIdBase, greaterThan(kPlanningIdBase + 100000));
    expect(kPrayerAlarmIdBase, greaterThan(kRamadanIdBase + 100000));
    expect(kPrayerAlarmIdBase, greaterThan(kWeeklyReportIdBase + 50000));
    expect(kPrayerAlarmIdEnd, lessThan(kTestAlarmId));
    expect(kPrayerAlarmIdEnd, lessThan(0x7fffffff));
    final d = DateTime(2026, 12, 10);
    for (final p in Prayer.values) {
      expect(
        prayerAlarmId(d, p),
        isNot(planningNotificationId(d, PlanKind.start)),
      );
      expect(
        prayerAlarmId(d, p),
        isNot(ramadanNotificationId(d, FastEvent.sehri)),
      );
    }
  });

  test('settings round-trip and junk is dropped', () {
    final s = PrayerAlarmSettings.none.toggled(Prayer.fajr, true).withLead(10);
    expect(PrayerAlarmSettings.decode(s.encode()), s);
    expect(PrayerAlarmSettings.decode('nonsense'), PrayerAlarmSettings.none);
    expect(PrayerAlarmSettings.decode(null).any, isFalse);
    expect(
      PrayerAlarmSettings.decode('{"on":["asr","x"],"lead":99}'),
      PrayerAlarmSettings.none.toggled(Prayer.asr, true),
    );
  });

  group('WaqtState', () {
    final day = DateTime(2026, 12, 10);
    final t = prayerTimes(day, dhaka);
    test('ends: Fajr→sunrise, Dhuhr→Asr, Isha→next Fajr', () {
      var s = WaqtState.of(
        t[Prayer.fajr].add(const Duration(minutes: 5)),
        dhaka,
        PrayerCustom.none,
      );
      expect((s.current, s.currentEnd), (Prayer.fajr, t.sunrise));
      expect(s.next, Prayer.dhuhr);
      s = WaqtState.of(
        t[Prayer.dhuhr].add(const Duration(minutes: 5)),
        dhaka,
        PrayerCustom.none,
      );
      expect((s.current, s.currentEnd), (Prayer.dhuhr, t[Prayer.asr]));
      s = WaqtState.of(
        t[Prayer.isha].add(const Duration(minutes: 5)),
        dhaka,
        PrayerCustom.none,
      );
      expect(s.current, Prayer.isha);
      expect(s.nextIsTomorrow, isTrue);
      expect(s.next, Prayer.fajr);
      expect(s.currentEnd, s.nextAt);
      // between sunrise and Dhuhr: no waqt
      s = WaqtState.of(
        t.sunrise.add(const Duration(minutes: 30)),
        dhaka,
        PrayerCustom.none,
      );
      expect(s.current, isNull);
    });
  });

  group('screen', () {
    Future<void> open(WidgetTester tester, Size size) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({'notifAsked': true});
      await appState.loadSettings();
      await appState.setPrayerAlarms(PrayerAlarmSettings.none);
      await tester.pumpWidget(
        MaterialApp(
          scaffoldMessengerKey: messengerKey,
          home: const PrayerTimesScreen(),
        ),
      );
      await tester.pump(const Duration(milliseconds: 600));
    }

    testWidgets('bell toggles, persists and triggers a sync', (tester) async {
      await open(tester, const Size(412, 1600));
      final before = appState.syncRuns;
      await tester.tap(find.byKey(const ValueKey('alarm-bell-asr')));
      await tester.pump(const Duration(milliseconds: 400));
      expect(appState.prayerAlarms.enabled, {Prayer.asr});
      expect(find.text('Alarm will ring at Asr time'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      expect(appState.syncRuns, greaterThan(before));
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      expect(
        PrayerAlarmSettings.decode(prefs.getString(AppState.kPrayerAlarmsKey)),
        appState.prayerAlarms,
      );
      await tester.tap(find.byKey(const ValueKey('alarm-bell-asr')));
      await tester.pump(const Duration(milliseconds: 400));
      expect(appState.prayerAlarms.any, isFalse);
      // master switch and lead
      await tester.ensureVisible(find.byKey(const ValueKey('alarm-all')));
      await tester.tap(find.byKey(const ValueKey('alarm-all')));
      await tester.pump(const Duration(milliseconds: 400));
      expect(appState.prayerAlarms.all, isTrue);
      await tester.ensureVisible(find.byKey(const ValueKey('alarm-lead')));
      await tester.tap(find.byKey(const ValueKey('alarm-lead')));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.tap(find.text('10 min before').last);
      await tester.pump(const Duration(milliseconds: 600));
      expect(appState.prayerAlarms.lead, 10);
      await appState.setPrayerAlarms(PrayerAlarmSettings.none);
    });

    testWidgets('tomorrow segment is read-only but keeps the bells', (
      tester,
    ) async {
      await open(tester, const Size(412, 1600));
      expect(find.byIcon(Icons.edit_rounded), findsNWidgets(5));
      await tester.tap(find.text('Tomorrow'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byIcon(Icons.edit_rounded), findsNothing);
      expect(find.byKey(const ValueKey('alarm-bell-isha')), findsOneWidget);
      expect(find.text('Passed'), findsNothing);
    });

    testWidgets('countdown text is shown and ticks without exceptions', (
      tester,
    ) async {
      await open(tester, const Size(412, 1600));
      expect(find.byKey(const ValueKey('next-prayer')), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      expect(find.byKey(const ValueKey('next-prayer')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    for (final w in [320.0, 360.0]) {
      testWidgets('Bangla at ${w.toInt()}dp fits', (tester) async {
        appLang.value = AppLang.bn;
        addTearDown(() => appLang.value = AppLang.en);
        await open(tester, Size(w, 1800));
        await appState.setPrayerAlarms(PrayerAlarmSettings.none.withAll(true));
        await tester.pump(const Duration(milliseconds: 400));
        await tester.tap(find.byKey(const ValueKey('prayer-info')));
        await tester.pump(const Duration(milliseconds: 600));
        expect(tester.takeException(), isNull);
        await appState.setPrayerAlarms(PrayerAlarmSettings.none);
      });
    }
  });
}

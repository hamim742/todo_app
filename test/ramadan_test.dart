import 'package:app/l10n/lang.dart';
import 'package:app/main.dart';
import 'package:app/state/app_state.dart';
import 'package:app/utils/prayer_times.dart';
import 'package:app/utils/ramadan.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_backend.dart';

/// "H:MM" on the Bangladesh clock (UTC+6), whatever the test machine's timezone.
String bst(DateTime d) {
  final b = d.toUtc().add(const Duration(hours: 6));
  return '${b.hour}:${b.minute.toString().padLeft(2, '0')}';
}

Future<void> settle(WidgetTester t, [int ms = 1500]) async {
  for (var i = 0; i < ms ~/ 100; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  final dhaka = districtById('dhaka');

  group('Sehri / Iftar times', () {
    // Islamic Foundation Bangladesh, Dhaka, Ramadan 1447 (2026)
    const ifb = {
      '2026-02-19': ('5:12', '17:58'),
      '2026-03-07': ('4:59', '18:06'),
      '2026-03-20': ('4:47', '18:11'),
    };
    for (final e in ifb.entries) {
      test('Dhaka ${e.key} matches the Islamic Foundation timetable', () {
        final t = fastTimes(DateTime.parse(e.key), dhaka);
        expect(bst(t.sehri), e.value.$1);
        expect(bst(t.iftar), e.value.$2);
      });
    }

    test('all 64 districts, sensible and east-earlier', () {
      expect(kDistricts.length, 64);
      expect(kDistricts.map((d) => d.id).toSet().length, 64);
      final day = DateTime(2027, 2, 20);
      for (final d in kDistricts) {
        final t = fastTimes(day, d);
        final s = t.sehri.toUtc().add(const Duration(hours: 6));
        final i = t.iftar.toUtc().add(const Duration(hours: 6));
        expect(s.hour, inInclusiveRange(4, 5), reason: d.id);
        expect(i.hour, inInclusiveRange(17, 18), reason: d.id);
      }
      // Sylhet is east of Rajshahi: the sun sets there earlier
      expect(
        fastTimes(
          day,
          districtById('sylhet'),
        ).iftar.isBefore(fastTimes(day, districtById('rajshahi')).iftar),
        isTrue,
      );
    });

    test('an unknown id falls back to Dhaka', () {
      expect(districtById('nowhere').id, 'dhaka');
      expect(districtById(null).id, 'dhaka');
    });
  });

  group('Ramadan dates', () {
    test(
      'Ramadan 1447 in Bangladesh: 19 Feb – Eid 21 Mar 2026 (Umm al-Qura −1)',
      () {
        final r = ramadanInfo(DateTime(2026, 3, 1, 12), adjustDays: -1);
        expect(r.isOn, isTrue);
        expect(r.start, DateTime(2026, 2, 19));
        expect(r.eid, DateTime(2026, 3, 21));
        expect(r.dayNumber, 11);
        expect(r.days.length, r.length);
        expect(r.length, inInclusiveRange(29, 30));
      },
    );

    test(
      'before Ramadan: the next one, days to go, and the Today card window',
      () {
        final now = DateTime(2027, 1, 20, 9);
        final r = ramadanInfo(now, adjustDays: -1);
        expect(r.isOn, isFalse);
        expect(r.start.year, 2027);
        expect(r.start.month, 2);
        expect(r.daysUntil(now), greaterThan(kRamadanLeadDays));
        expect(showRamadanCard(now, adjustDays: -1), isFalse);
        final close = r.start.subtract(const Duration(days: 3));
        expect(showRamadanCard(close, adjustDays: -1), isTrue);
        expect(showRamadanCard(DateTime(2026, 9, 1), adjustDays: -1), isFalse);
      },
    );

    test('next event: Sehri, then Iftar, then the next Sehri; none after the last Iftar', () {
      final r = ramadanInfo(DateTime(2026, 3, 1), adjustDays: -1);
      final t = fastTimes(DateTime(2026, 3, 1), dhaka);
      final before = nextFastEvent(
        t.sehri.subtract(const Duration(hours: 1)),
        r,
        dhaka,
      )!;
      expect(before.event, FastEvent.sehri);
      expect(before.at, t.sehri);
      final midday = nextFastEvent(
        t.sehri.add(const Duration(hours: 6)),
        r,
        dhaka,
      )!;
      expect(midday.event, FastEvent.iftar);
      expect(midday.at, t.iftar);
      final evening = nextFastEvent(
        t.iftar.add(const Duration(minutes: 1)),
        r,
        dhaka,
      )!;
      expect(evening.event, FastEvent.sehri);
      expect(evening.dayNumber, 12);
      final lastIftar = fastTimes(r.days.last, dhaka).iftar;
      expect(
        nextFastEvent(lastIftar.add(const Duration(minutes: 1)), r, dhaka),
        isNull,
      );
    });

    test('countdown wording rounds up to the minute', () {
      expect(countdownLabel(const Duration(minutes: 135)), '2 h 15 min');
      expect(countdownLabel(const Duration(minutes: 59, seconds: 10)), '1 h');
      expect(countdownLabel(const Duration(seconds: 20)), '1 min');
      expect(countdownLabel(const Duration(hours: 3)), '3 h');
    });
  });

  group('alarms', () {
    final r = ramadanInfo(DateTime(2026, 3, 1), adjustDays: -1);
    final now = DateTime(2026, 3, 1, 12);

    test('nothing when both are off', () {
      expect(planRamadanAlarms(now: now, r: r, district: dhaka), isEmpty);
    });

    test('Sehri 45 min before it ends, Iftar on time, for the next week, never in the past', () {
      final a = planRamadanAlarms(
        now: now,
        r: r,
        district: dhaka,
        sehriLead: 45,
        iftarLead: 0,
      );
      // today: Sehri already passed → only Iftar; then 7 more days with both
      expect(a.where((x) => x.event == FastEvent.sehri).length, 7);
      expect(a.where((x) => x.event == FastEvent.iftar).length, 8);
      expect(a.every((x) => x.at.isAfter(now)), isTrue);
      expect(a.map((x) => x.id).toSet().length, a.length);
      expect(
        a.every((x) => x.id >= kRamadanIdBase && x.id < 2147483000),
        isTrue,
      );
      final firstSehri = a.firstWhere((x) => x.event == FastEvent.sehri);
      final day2 = fastTimes(DateTime(2026, 3, 2), dhaka);
      expect(firstSehri.at, day2.sehri.subtract(const Duration(minutes: 45)));
      expect(firstSehri.title, contains('Sehri'));
      expect(a.first.title, contains('Iftar'));
    });

    test('stops at Eid', () {
      final late = DateTime(2026, 3, 18, 12);
      final a = planRamadanAlarms(
        now: late,
        r: r,
        district: dhaka,
        iftarLead: 10,
      );
      expect(a.every((x) => x.at.isBefore(r.eid)), isTrue);
      expect(a.first.title, '🌅 Iftar in 10 min');
    });
  });

  group('goal templates', () {
    final r = ramadanInfo(DateTime(2026, 3, 1), adjustDays: -1);

    test('Quran: one daily task after Fajr, target the day before Eid', () {
      final now = DateTime(2026, 3, 1, 12);
      final g = ramadanGoalTemplate(RamadanGoal.quran, r, dhaka, now);
      expect(g.target, DateTime(2026, 3, 20));
      expect(g.tasks.single.repeat, 'daily');
      expect(g.tasks.single.dueAt.isAfter(now), isTrue);
      expect(g.tasks.single.dueAt.hour, inInclusiveRange(5, 6));
    });

    test(
      'Eid shopping and Zakat: dated inside Ramadan, nothing in the past',
      () {
        final now = DateTime(2026, 3, 10, 22);
        for (final k in [RamadanGoal.eidShopping, RamadanGoal.zakat]) {
          final g = ramadanGoalTemplate(k, r, dhaka, now);
          expect(g.tasks.length, 3);
          for (final t in g.tasks) {
            expect(t.dueAt.isAfter(now), isTrue, reason: t.title);
            expect(t.dueAt.isBefore(r.eid), isTrue, reason: t.title);
          }
        }
      },
    );
  });

  group('screens', () {
    late DateTime Function() realClock;
    setUp(() => realClock = AppState.clock);
    tearDown(() => AppState.clock = realClock);

    Future<void> boot(WidgetTester tester, DateTime now) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        appState.stopTicker();
        tester.view.reset();
      });
      SharedPreferences.setMockInitialValues({'notifAsked': true});
      AppState.clock = () => now;
      await appState.loadSettings();
      appState.hijriAdjust = -1;
      await tester.pumpWidget(const TodoApp());
      appState.start();
      await settle(tester, 2500);
    }

    testWidgets(
      'during Ramadan: countdown card on Today, Sehri alarm in one tap',
      (tester) async {
        final server = FakeServer();
        await http.runWithClient(() async {
          await boot(tester, DateTime(2026, 3, 1, 13));
          expect(find.byKey(const ValueKey('ramadan-card')), findsOneWidget);
          expect(find.text('Ramadan 11 · Dhaka'), findsOneWidget);
          expect(find.text('Iftar in'), findsOneWidget);
          expect(
            find.byKey(const ValueKey('ramadan-countdown')),
            findsOneWidget,
          );

          await tester.tap(find.byKey(const ValueKey('ramadan-sehri-alarm')));
          await settle(tester, 600);
          expect(appState.sehriAlarmLead, 45);
          expect(
            find.byKey(const ValueKey('ramadan-sehri-alarm')),
            findsNothing,
          );
          expect(tester.takeException(), isNull);
        }, () => server.client());
      },
    );

    testWidgets('Ramadan screen: district, timetable, goal template', (
      tester,
    ) async {
      final server = FakeServer();
      await http.runWithClient(() async {
        await boot(tester, DateTime(2026, 3, 1, 13));
        await tester.tap(find.byKey(const ValueKey('ramadan-card')));
        await settle(tester, 1200);
        expect(find.text('Ramadan'), findsWidgets);

        await tester.tap(find.byKey(const ValueKey('ramadan-district')));
        await settle(tester, 800);
        await tester.enterText(
          find.byKey(const ValueKey('district-search')),
          'syl',
        );
        await settle(tester, 300);
        await tester.tap(find.byKey(const ValueKey('district-sylhet')));
        await settle(tester, 800);
        expect(appState.ramadanDistrictId, 'sylhet');
        expect(find.text('Ramadan 11 · Sylhet'), findsOneWidget);

        await tester.ensureVisible(
          find.byKey(const ValueKey('ramadan-goal-quran')),
        );
        await settle(tester, 300);
        await tester.tap(find.byKey(const ValueKey('ramadan-goal-quran')));
        await settle(tester, 1500);
        expect(
          appState.goals.any((g) => g.title == 'Finish the Quran this Ramadan'),
          isTrue,
        );
        expect(
          appState.tasks.any(
            (t) => t.title == 'Read the Quran (1 juz)' && t.repeat == 'daily',
          ),
          isTrue,
        );

        await tester.dragUntilVisible(
          find.byKey(const ValueKey('ramadan-day-30')),
          find.byType(ListView).first,
          const Offset(0, -400),
        );
        expect(find.byKey(const ValueKey('ramadan-day-30')), findsOneWidget);
        expect(tester.takeException(), isNull);
      }, () => server.client());
    });

    testWidgets('far from Ramadan: no card on Today, but Settings opens it', (
      tester,
    ) async {
      final server = FakeServer();
      await http.runWithClient(() async {
        await boot(tester, DateTime(2026, 9, 1, 10));
        expect(find.byKey(const ValueKey('ramadan-card')), findsNothing);
        appState.tabRequest.value = 3;
        await settle(tester, 800);
        await tester.dragUntilVisible(
          find.byKey(const ValueKey('ramadan-row')),
          find.byType(Scrollable).first,
          const Offset(0, -300),
        );
        await tester.ensureVisible(find.byKey(const ValueKey('ramadan-row')));
        await settle(tester, 300);
        await tester.tap(find.byKey(const ValueKey('ramadan-row')));
        await settle(tester, 1200);
        expect(find.text('Ramadan is coming'), findsOneWidget);
        await tester.dragUntilVisible(
          find.byKey(const ValueKey('ramadan-day-1')),
          find.byType(ListView).first,
          const Offset(0, -300),
        );
        expect(find.byKey(const ValueKey('ramadan-day-1')), findsOneWidget);
        expect(tester.takeException(), isNull);
      }, () => server.client());
    });

    testWidgets('Bangla at 360dp: card and screen render without overflow', (
      tester,
    ) async {
      addTearDown(() => appLang.value = AppLang.en);
      final server = FakeServer();
      await http.runWithClient(() async {
        await boot(tester, DateTime(2026, 3, 1, 3));
        appLang.value =
            AppLang.bn; // after boot: loading settings sets the language
        tester.view.physicalSize = const Size(360, 740);
        await settle(tester, 600);
        expect(find.text('সেহরি শেষ হতে বাকি'), findsOneWidget);
        expect(find.text('রমজান ১১ · ঢাকা'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('ramadan-card')));
        await settle(tester, 1200);
        await tester.dragUntilVisible(
          find.byKey(const ValueKey('ramadan-day-30')),
          find.byType(ListView).first,
          const Offset(0, -400),
        );
        expect(tester.takeException(), isNull);
      }, () => server.client());
    });
  });
}

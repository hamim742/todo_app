import 'dart:convert';
import 'dart:io';

import 'package:app/l10n/lang.dart';
import 'package:app/main.dart';
import 'package:app/screens/ramadan_screen.dart';
import 'package:app/state/app_state.dart';
import 'package:app/utils/prayer_times.dart';
import 'package:app/utils/ramadan.dart';
import 'package:flutter/foundation.dart' show Uint8List;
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
    // shared/ramadan-fixtures.json — the website checks the same file (frontend: npm run check:ramadan)
    final fx = jsonDecode(
      File('test/fixtures/ramadan-fixtures.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    for (final c in (fx['fastTimes'] as List).cast<Map<String, dynamic>>()) {
      test(
        '${c['district']} ${c['date']} matches the Islamic Foundation timetable',
        () {
          final t = fastTimes(
            DateTime.parse(c['date'] as String),
            districtById(c['district'] as String),
          );
          expect(bst(t.sehri), c['sehri']);
          expect(bst(t.iftar), c['iftar']);
        },
      );
    }
    for (final c in (fx['ramadan'] as List).cast<Map<String, dynamic>>()) {
      test('Ramadan dates around ${c['now']}', () {
        final r = ramadanInfo(
          DateTime.parse(c['now'] as String),
          adjustDays: c['adjust'] as int,
        );
        expect(r.start, DateTime.parse(c['start'] as String));
        expect(r.eid, DateTime.parse(c['eid'] as String));
        expect(r.dayNumber, c['dayNumber']);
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

  group('ashras and compact labels', () {
    test('1–10 mercy, 11–20 forgiveness, 21–end salvation', () {
      expect(ashraOf(1), Ashra.rahmah);
      expect(ashraOf(10), Ashra.rahmah);
      expect(ashraOf(11), Ashra.maghfirah);
      expect(ashraOf(20), Ashra.maghfirah);
      expect(ashraOf(21), Ashra.najat);
      expect(ashraOf(30), Ashra.najat);
      expect(ashraRange(Ashra.najat, 29), (21, 29));
      expect(ashraTitle(Ashra.najat, 29), 'Last 9 days · Salvation');
    });

    test('short date, weekday and clock fit a narrow column', () {
      final d = DateTime(2027, 2, 11, 17, 5);
      expect(dayMonthShort(d), '11 Feb');
      expect(weekdayShort(d), 'Thu');
      expect(clock12(d), '5:05');
      expect(clock12(DateTime(2027, 2, 11, 0, 30)), '12:30');
    });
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
          find.byType(Scrollable).first,
          const Offset(0, -400),
        );
        expect(find.byKey(const ValueKey('ramadan-day-30')), findsOneWidget);
        expect(tester.takeException(), isNull);
      }, () => server.client());
    });

    testWidgets(
      'far from Ramadan: no card on Today, but the Ibadat tab opens it',
      (tester) async {
        final server = FakeServer();
        await http.runWithClient(() async {
          await boot(tester, DateTime(2026, 9, 1, 10));
          expect(find.byKey(const ValueKey('ramadan-card')), findsNothing);
          appState.tabRequest.value = 4; // the Ibadat tab
          await settle(tester, 800);
          await tester.dragUntilVisible(
            find.byKey(const ValueKey('ibadat-ramadan')),
            find.byType(Scrollable).first,
            const Offset(0, -300),
          );
          await tester.ensureVisible(
            find.byKey(const ValueKey('ibadat-ramadan')),
          );
          await settle(tester, 300);
          await tester.tap(find.byKey(const ValueKey('ibadat-ramadan')));
          await settle(tester, 1200);
          expect(find.text('Ramadan is coming'), findsOneWidget);
          await tester.dragUntilVisible(
            find.byKey(const ValueKey('ramadan-day-1')),
            find.byType(Scrollable).first,
            const Offset(0, -300),
          );
          expect(find.byKey(const ValueKey('ramadan-day-1')), findsOneWidget);
          expect(tester.takeException(), isNull);
        }, () => server.client());
      },
    );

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
          find.byType(Scrollable).first,
          const Offset(0, -400),
        );
        expect(tester.takeException(), isNull);
      }, () => server.client());
    });

    testWidgets('timetable: three ashra sections, quick jump, day details', (
      tester,
    ) async {
      final server = FakeServer();
      await http.runWithClient(() async {
        await boot(tester, DateTime(2026, 3, 1, 13));
        await tester.tap(find.byKey(const ValueKey('ramadan-card')));
        await settle(tester, 1200);
        for (final a in ['rahmah', 'maghfirah', 'najat']) {
          expect(find.byKey(ValueKey('ashra-$a')), findsOneWidget);
        }
        expect(find.text('First 10 days · Mercy'), findsOneWidget);

        // jump to the last ten days
        await tester.ensureVisible(
          find.byKey(const ValueKey('ramadan-jump-najat')),
        );
        await tester.tap(find.byKey(const ValueKey('ramadan-jump-najat')));
        await settle(tester, 800);
        final y = tester
            .getTopLeft(find.byKey(const ValueKey('ashra-najat')))
            .dy;
        expect(y, inInclusiveRange(0, 300));

        // back to today (day 11), which is highlighted
        await tester.ensureVisible(
          find.byKey(const ValueKey('ramadan-jump-today')),
        );
        await settle(tester, 300);
        await tester.tap(find.byKey(const ValueKey('ramadan-jump-today')));
        await settle(tester, 800);
        expect(find.text('Today'), findsWidgets);

        // a day's details
        await tester.ensureVisible(
          find.byKey(const ValueKey('ramadan-day-11')),
        );
        await settle(tester, 300);
        await tester.tap(find.byKey(const ValueKey('ramadan-day-11')));
        await settle(tester, 800);
        expect(find.byKey(const ValueKey('ramadan-day-sheet')), findsOneWidget);
        expect(find.textContaining('Fast:'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('ramadan-day-countdown')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      }, () => server.client());
    });

    testWidgets('download: the timetable is saved as a PNG image', (
      tester,
    ) async {
      final real = shareRamadanImage;
      addTearDown(() => shareRamadanImage = real);
      Uint8List? png;
      String? name;
      shareRamadanImage = (bytes, fileName, text) async {
        png = bytes;
        name = fileName;
        return true;
      };
      final server = FakeServer();
      await http.runWithClient(() async {
        await boot(tester, DateTime(2026, 3, 1, 13));
        await tester.tap(find.byKey(const ValueKey('ramadan-card')));
        await settle(tester, 1200);
        await tester.tap(find.byKey(const ValueKey('ramadan-download')));
        await settle(tester, 1200);
        expect(find.byType(RamadanPoster), findsOneWidget);
        expect(find.text('Last 10 days · Salvation'), findsOneWidget);

        await tester.runAsync(() async {
          await tester.tap(find.byKey(const ValueKey('ramadan-save-image')));
          for (var i = 0; i < 50 && png == null; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 100));
            await tester.pump();
          }
        });
        expect(png, isNotNull);
        expect(png!.sublist(1, 4), [0x50, 0x4E, 0x47]); // "PNG"
        expect(name, 'gochano-life-ramadan-2026-dhaka.png');
        expect(tester.takeException(), isNull);
      }, () => server.client());
    });
  });
}

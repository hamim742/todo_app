import 'dart:convert';
import 'dart:io';

import 'package:app/l10n/lang.dart';
import 'package:app/main.dart';
import 'package:app/models/models.dart';
import 'package:app/services/notification_service.dart';
import 'package:app/state/app_state.dart';
import 'package:app/utils/prayer_anchor.dart';
import 'package:app/utils/prayer_times.dart';
import 'package:app/utils/voice_parser.dart';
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

  group('prayer times', () {
    test('Dhaka, 3 Dec 2026, matches the Islamic Foundation list', () {
      final t = prayerTimes(DateTime(2026, 12, 3), dhaka);
      expect(bst(t[Prayer.dhuhr]), '11:49');
      expect(bst(t[Prayer.asr]), '15:36');
      expect(bst(t[Prayer.maghrib]), '17:12');
      expect(bst(t[Prayer.isha]), '18:32');
    });

    test('Fajr, 5 Dec 2026', () {
      expect(
        bst(prayerTimes(DateTime(2026, 12, 5), dhaka)[Prayer.fajr]),
        '5:08',
      );
    });

    test('in order, every district, all year', () {
      for (final d in kDistricts) {
        for (final day in [DateTime(2027, 1, 15), DateTime(2027, 6, 21)]) {
          final t = prayerTimes(day, d);
          expect(t[Prayer.fajr].isBefore(t.sunrise), isTrue, reason: d.id);
          expect(t.sunrise.isBefore(t[Prayer.dhuhr]), isTrue, reason: d.id);
          expect(t[Prayer.dhuhr].isBefore(t[Prayer.asr]), isTrue, reason: d.id);
          expect(
            t[Prayer.asr].isBefore(t[Prayer.maghrib]),
            isTrue,
            reason: d.id,
          );
          expect(
            t[Prayer.maghrib].isBefore(t[Prayer.isha]),
            isTrue,
            reason: d.id,
          );
        }
      }
    });
  });

  group('anchor', () {
    test('encode / parse / label / offsets', () {
      const a = PrayerAnchor(Prayer.asr, AnchorWhen.after);
      expect(a.encode(), 'asr:after');
      expect(PrayerAnchor.parse('asr:after'), a);
      expect(PrayerAnchor.parse('lunch:after'), isNull);
      expect(PrayerAnchor.parse(null), isNull);
      expect(a.label, 'After Asr');
      final day = DateTime(2026, 12, 3);
      final asr = prayerTimes(day, dhaka)[Prayer.asr];
      expect(a.timeOn(day, dhaka), asr.add(const Duration(minutes: 30)));
      expect(
        const PrayerAnchor(Prayer.maghrib, AnchorWhen.after).timeOn(day, dhaka),
        prayerTimes(
          day,
          dhaka,
        )[Prayer.maghrib].add(const Duration(minutes: 20)),
      );
      expect(
        const PrayerAnchor(Prayer.isha, AnchorWhen.before).timeOn(day, dhaka),
        prayerTimes(
          day,
          dhaka,
        )[Prayer.isha].subtract(const Duration(minutes: 30)),
      );
    });

    test('realign moves a time to the anchor on the same day; no anchor = unchanged', () {
      final d = DateTime(2027, 1, 20, 8, 0);
      expect(realignToAnchor(d, null), d);
      expect(
        realignToAnchor(d, 'fajr:after', dhaka),
        const PrayerAnchor(
          Prayer.fajr,
          AnchorWhen.after,
        ).timeOn(DateTime(2027, 1, 20), dhaka),
      );
    });

    test('Task keeps its anchor through JSON', () {
      final t = Task(
        id: 'a',
        title: 'walk',
        dueAt: DateTime(2027, 1, 1, 6),
        remindBefore: 0,
        priority: 'medium',
        completed: false,
        anchor: 'fajr:after',
      );
      expect(Task.fromJson(t.toJson()).anchor, 'fajr:after');
      expect(t.copyWith(clearAnchor: true).anchor, isNull);
      expect(t.copyWith(title: 'x').anchor, 'fajr:after');
    });
  });

  group('parser (shared/prayer-anchor-fixtures.json)', () {
    final fx = jsonDecode(
      File('test/fixtures/prayer-anchor-fixtures.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final now = DateTime.parse(fx['now'] as String);
    for (final c in (fx['cases'] as List).cast<Map<String, dynamic>>()) {
      test(c['input'], () {
        final p = parseVoiceTask(
          c['input'] as String,
          now: now,
          district: dhaka,
        );
        expect(p.title, c['title']);
        expect(p.anchor, c['anchor']);
        if (c['repeat'] != null) expect(p.repeat, c['repeat']);
        final day = DateTime(
          now.year,
          now.month,
          now.day + (c['dayOffset'] as int),
        );
        final at = PrayerAnchor.parse(c['anchor'] as String)!
            .timeOn(day, dhaka);
        expect(
          p.dueAt,
          DateTime(at.year, at.month, at.day, at.hour, at.minute),
        );
      });
    }
    for (final c in (fx['clockWins'] as List).cast<Map<String, dynamic>>()) {
      test('a clock time wins: ${c['input']}', () {
        final p = parseVoiceTask(
          c['input'] as String,
          now: now,
          district: dhaka,
        );
        expect(p.title, c['title']);
        expect(p.anchor, isNull);
        expect(p.dueAt!.hour, c['hour']);
        expect(p.dueAt!.minute, c['minute']);
      });
    }

    test('nothing prayer-like is left alone', () {
      final p = parseVoiceTask(
        'আগে বাজার তারপর ফোন',
        now: now,
        district: dhaka,
      );
      expect(p.anchor, isNull);
    });
  });

  group('alarms', () {
    test('a daily repeat tied to a prayer rings at the prayer each day, not at a fixed clock time', () {
      final now = DateTime.now();
      final first = const PrayerAnchor(Prayer.fajr, AnchorWhen.after).timeOn(
        DateTime(now.year, now.month, now.day + 1),
        currentPrayerDistrict(),
      );
      final t = Task(
        id: 'walk',
        title: 'walk',
        dueAt: first,
        remindBefore: 0,
        priority: 'medium',
        completed: false,
        repeat: 'daily',
        anchor: 'fajr:after',
      );
      final plan = planTaskAlarms([t], now);
      expect(plan.length, greaterThan(1));
      for (final a in plan) {
        final day = DateTime(a.at.year, a.at.month, a.at.day);
        expect(
          a.at,
          const PrayerAnchor(
            Prayer.fajr,
            AnchorWhen.after,
          ).timeOn(day, currentPrayerDistrict()),
        );
      }
    });
  });

  group('screens', () {
    late DateTime Function() realClock;
    setUp(() => realClock = AppState.clock);
    tearDown(() => AppState.clock = realClock);

    Future<FakeServer> boot(WidgetTester tester) async {
      tester.view.physicalSize = const Size(412, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        appState.stopTicker();
        tester.view.reset();
      });
      SharedPreferences.setMockInitialValues({'notifAsked': true});
      final server = FakeServer();
      await appState.loadSettings();
      // the prefs instance outlives a test: undo a switch flipped by an earlier one
      await appState.setPrayerTimesEnabled(true);
      return server;
    }

    testWidgets(
      'task form: "After Asr" sets the time, saves the anchor, shows it on the card',
      (tester) async {
        final server = await boot(tester);
        await http.runWithClient(() async {
          await tester.pumpWidget(const TodoApp());
          appState.start();
          await settle(tester, 2500);
          await tester.tap(find.text('New task'));
          await settle(tester, 800);
          await tester.enterText(find.byType(TextField).first, 'Call mom');
          await tester.tap(find.text('Tomorrow').last);
          await settle(tester, 300);
          await tester.tap(find.byKey(const ValueKey('prayer-chip')));
          await settle(tester, 800);
          await tester.tap(find.byKey(const ValueKey('anchor-asr-after')));
          await settle(tester, 800);

          final now = DateTime.now();
          final expected = const PrayerAnchor(Prayer.asr, AnchorWhen.after)
              .timeOn(
                DateTime(now.year, now.month, now.day + 1),
                appState.ramadanDistrict,
              );
          final summary = tester
              .widget<Text>(find.byKey(const ValueKey('when-summary')))
              .data!;
          expect(summary, contains('After Asr'));

          await tester.ensureVisible(find.text('Save task'));
          await tester.tap(find.text('Save task'));
          await settle(tester, 1500);
          final saved = server.tasks.singleWhere(
            (t) => t['title'] == 'Call mom',
          );
          expect(saved['anchor'], 'asr:after');
          expect(DateTime.parse(saved['dueAt'] as String).toLocal(), expected);
          expect(find.textContaining('After Asr'), findsWidgets); // on the card
          expect(tester.takeException(), isNull);
        }, () => server.client());
      },
    );

    testWidgets('a clock time unties the task from the prayer', (tester) async {
      final server = await boot(tester);
      await http.runWithClient(() async {
        await tester.pumpWidget(const TodoApp());
        appState.start();
        await settle(tester, 2500);
        await tester.tap(find.text('New task'));
        await settle(tester, 800);
        await tester.tap(find.text('Tomorrow').last);
        await tester.tap(find.byKey(const ValueKey('prayer-chip')));
        await settle(tester, 800);
        await tester.tap(find.byKey(const ValueKey('anchor-fajr-before')));
        await settle(tester, 800);
        expect(find.textContaining('Before Fajr'), findsWidgets);
        await tester.tap(find.textContaining('9:00 AM').first);
        await settle(tester, 300);
        final summary = tester
            .widget<Text>(find.byKey(const ValueKey('when-summary')))
            .data!;
        expect(summary, isNot(contains('Fajr')));
        expect(find.text('By prayer time…'), findsOneWidget);
      }, () => server.client());
    });

    testWidgets(
      'changing the district moves anchored tasks to that district\'s prayer time',
      (tester) async {
        final server = await boot(tester);
        final now = DateTime.now();
        final day = DateTime(now.year, now.month, now.day + 2);
        final dhakaTime = const PrayerAnchor(
          Prayer.maghrib,
          AnchorWhen.before,
        ).timeOn(day, dhaka);
        final t = server.addTask('bazar', due: dhakaTime);
        t['anchor'] = 'maghrib:before';
        server.addTask(
          'plain',
          due: DateTime(day.year, day.month, day.day, 15),
        );
        await http.runWithClient(() async {
          await tester.pumpWidget(const TodoApp());
          appState.start();
          await settle(tester, 2500);
          await appState.setRamadanDistrict('sylhet');
          await settle(tester, 1500);
          final sylhet = const PrayerAnchor(
            Prayer.maghrib,
            AnchorWhen.before,
          ).timeOn(day, districtById('sylhet'));
          final moved = server.tasks.singleWhere((x) => x['title'] == 'bazar');
          expect(DateTime.parse(moved['dueAt'] as String).toLocal(), sylhet);
          expect(moved['anchor'], 'maghrib:before');
          expect(
            sylhet.isBefore(dhakaTime),
            isTrue,
          ); // the sun sets earlier in the east
          final plain = server.tasks.singleWhere((x) => x['title'] == 'plain');
          expect(DateTime.parse(plain['dueAt'] as String).toLocal().hour, 15);
        }, () => server.client());
      },
    );

    testWidgets(
      'Settings → Prayer times shows today\'s times and the next prayer',
      (tester) async {
        final server = await boot(tester);
        await http.runWithClient(() async {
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
          for (final p in ['fajr', 'dhuhr', 'asr', 'maghrib', 'isha']) {
            expect(find.byKey(ValueKey('prayer-$p')), findsOneWidget);
          }
          expect(find.byKey(const ValueKey('next-prayer')), findsOneWidget);

          await tester.tap(find.byKey(const ValueKey('prayer-toggle')));
          await settle(tester, 300);
          expect(appState.prayerTimesEnabled, isFalse);
          expect(tester.takeException(), isNull);
        }, () => server.client());
      },
    );

    testWidgets('Bangla at 360dp: the prayer sheet and screen fit', (
      tester,
    ) async {
      final server = await boot(tester);
      addTearDown(() => appLang.value = AppLang.en);
      await http.runWithClient(() async {
        await tester.pumpWidget(const TodoApp());
        appState.start();
        await settle(tester, 2500);
        appLang.value = AppLang.bn;
        tester.view.physicalSize = const Size(360, 740);
        await settle(tester, 600);
        await tester.tap(find.text('নতুন কাজ'));
        await settle(tester, 800);
        await tester.ensureVisible(find.byKey(const ValueKey('prayer-chip')));
        await tester.tap(find.byKey(const ValueKey('prayer-chip')));
        await settle(tester, 800);
        expect(find.text('আসর'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('anchor-isha-after')));
        await settle(tester, 600);
        expect(find.textContaining('এশার পরে'), findsWidgets);
        expect(tester.takeException(), isNull);
      }, () => server.client());
    });
  });
}

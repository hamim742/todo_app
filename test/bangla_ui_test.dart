import 'package:app/l10n/lang.dart';
import 'package:app/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_backend.dart';

Future<void> pumpFor(WidgetTester t, [int ms = 500]) async {
  for (var i = 0; i < ms ~/ 100; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<void> scrollTo(
  WidgetTester tester,
  Finder f, {
  double delta = 200,
}) async {
  await tester.scrollUntilVisible(
    f,
    delta,
    scrollable: find.byType(Scrollable).last,
  );
  await pumpFor(tester, 300);
}

final _bnDigit = RegExp('[০-৯]');
final _latinDigit = RegExp('[0-9]');

void main() {
  tearDown(
    () => appLang.value = AppLang.en,
  ); // the rest of the suite runs in English

  for (final dark in [false, true]) {
    testWidgets(
      'Bangla UI, 360dp ${dark ? 'dark' : 'light'}: every tab, the task form and Settings render without overflow',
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
          'uiLang': 'bn',
        });
        appState.resetForTest();
        await appState.loadSettings();
        expect(appLang.value, AppLang.bn);
        final server = FakeServer()
          ..addTask('গাছে পানি দেওয়া')
          ..addTask(
            'অর্থ বিভাগে ত্রৈমাসিক প্রতিবেদন জমা দেওয়া',
            due: DateTime.now().add(const Duration(days: 1, hours: 3)),
          )
          ..addTask(
            'পুরোনো কাজ',
            due: DateTime.now().subtract(const Duration(days: 2)),
          );

        await http.runWithClient(() async {
          await tester.pumpWidget(const TodoApp());
          appState.start();
          await pumpFor(tester, 2500);

          // Today header: Bangla date + "<বঙ্গাব্দ> · <হিজরি> (আনুমানিক)", all digits Bangla
          final cal = tester
              .widget<Text>(find.byKey(const ValueKey('calendar-line')))
              .data!;
          expect(cal, contains(' · '));
          expect(cal, contains('(আনুমানিক)'));
          expect(cal, contains(_bnDigit));
          expect(cal, isNot(contains(_latinDigit)));
          expect(find.text('নতুন কাজ'), findsOneWidget);

          for (final label in ['সামনে', 'নামাজ', 'লক্ষ্য', 'সেটিংস', 'আজ']) {
            await tester.tap(find.text(label).last);
            await pumpFor(tester, 800);
            expect(tester.takeException(), isNull, reason: 'tab $label');
          }
          await tester.tap(find.byKey(const ValueKey('open-completed')));
          await pumpFor(tester, 800);
          expect(find.text('শেষ করা কাজ'), findsWidgets);
          expect(tester.takeException(), isNull, reason: 'completed page');
          await tester.binding.handlePopRoute(); // system back
          await pumpFor(tester, 800);

          // the new-task form in Bangla
          await tester.tap(find.text('নতুন কাজ'));
          await pumpFor(tester, 800);
          expect(find.text('কী করতে হবে?'), findsOneWidget);
          expect(find.text('আগামীকাল'), findsWidgets);
          expect(tester.takeException(), isNull, reason: 'task form');
          Navigator.of(tester.element(find.text('কী করতে হবে?')))
              .pop(); // close the sheet
          await pumpFor(tester, 800);

          // Settings: language + calendar rows, scrolled through to the end
          await tester.tap(find.text('সেটিংস').last);
          await pumpFor(tester, 800);
          await scrollTo(tester, find.byKey(const ValueKey('language-row')));
          expect(find.text('Language / ভাষা'), findsOneWidget);
          await scrollTo(tester, find.byKey(const ValueKey('calendar-row')));
          expect(find.text('হিজরি তারিখ'), findsOneWidget);
          expect(
            find.text('−১ দিন'),
            findsOneWidget,
          ); // default Hijri adjustment
          await scrollTo(tester, find.text('ভার্সন'));
          expect(tester.takeException(), isNull, reason: 'settings');

          // signed-in layout of Settings too
          await appState.signIn(
            email: FakeServer.accountEmail,
            password: 'secret12',
          );
          await tester.tap(find.text('সেটিংস').last);
          await pumpFor(tester, 1000);
          await scrollTo(tester, find.text('Hamim'), delta: -300);
          expect(find.text('Hamim'), findsWidgets);
          expect(find.text('লগআউট'), findsWidgets);
          expect(tester.takeException(), isNull, reason: 'signed-in settings');
        }, server.client);
      },
    );
  }

  testWidgets(
    'switching the language in Settings re-renders the whole app live and is remembered',
    (tester) async {
      tester.view.physicalSize = const Size(412, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        appState.stopTicker();
        tester.view.reset();
      });
      SharedPreferences.setMockInitialValues({
        'notifAsked': true,
        'uiLang': 'en',
      });
      appState.resetForTest();
      await appState.loadSettings();
      final server = FakeServer()..addTask('Water the plants');

      await http.runWithClient(() async {
        await tester.pumpWidget(const TodoApp());
        appState.start();
        await pumpFor(tester, 2500);
        await tester.tap(find.text('Settings').last);
        await pumpFor(tester, 1000);
        await scrollTo(tester, find.byKey(const ValueKey('lang-bn')));
        expect(find.text('PREFERENCES'), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('lang-bn')));
        await pumpFor(tester, 800);

        expect(appLang.value, AppLang.bn);
        expect(
          (await SharedPreferences.getInstance()).getString('uiLang'),
          'bn',
        );
        // still on Settings (state kept), now in Bangla — nav bar included
        expect(find.text('সাধারণ'), findsOneWidget);
        expect(find.text('PREFERENCES'), findsNothing);
        expect(find.text('সেটিংস'), findsWidgets);
        expect(find.text('আজ'), findsWidgets);
        expect(tester.takeException(), isNull);

        // Today in Bangla
        await tester.tap(find.text('আজ').last);
        await pumpFor(tester, 800);
        expect(
          find.text('গাছে পানি দেওয়া'),
          findsNothing,
        ); // task titles are never translated
        expect(find.text('Water the plants'), findsOneWidget);
        expect(find.text('নতুন কাজ'), findsOneWidget);

        // and back to English
        await tester.tap(find.text('সেটিংস').last);
        await pumpFor(tester, 800);
        await scrollTo(tester, find.byKey(const ValueKey('lang-en')));
        await tester.tap(find.byKey(const ValueKey('lang-en')));
        await pumpFor(tester, 800);
        expect(appLang.value, AppLang.en);
        expect(
          (await SharedPreferences.getInstance()).getString('uiLang'),
          'en',
        );
        expect(find.text('PREFERENCES'), findsOneWidget);
        expect(find.text('Settings'), findsWidgets);
        expect(tester.takeException(), isNull);
      }, server.client);
    },
  );

  test('new installs start in Bangla, and the voice language follows the UI language', () async {
    final saved = defaultAppLang;
    addTearDown(() => defaultAppLang = saved);
    defaultAppLang = AppLang
        .bn; // the shipped default (the test config switches it to English)
    SharedPreferences.setMockInitialValues({});
    appState.resetForTest();
    await appState.loadSettings();
    expect(appLang.value, AppLang.bn);
    expect(appState.voiceLanguage, 'bn');
    expect(appState.hijriAdjust, -1);

    await appState.setUiLanguage(AppLang.en);
    expect(
      appState.voiceLanguage,
      'en',
    ); // never chosen explicitly → follows the UI
    await appState.setVoiceLanguage('bn');
    await appState.setUiLanguage(AppLang.en);
    expect(appState.voiceLanguage, 'bn'); // an explicit choice sticks
  });
}

// Polish pass from real-user testing: Back goes to Today first, forms don't pop the keyboard back up and ask
// before throwing typed text away, small-screen layout, wording and numbers.
import 'package:app/l10n/lang.dart';
import 'package:app/main.dart';
import 'package:app/models/ibadat.dart';
import 'package:app/screens/expenses_screen.dart';
import 'package:app/screens/ibadat_screen.dart';
import 'package:app/screens/qibla_screen.dart';
import 'package:app/services/api_client.dart';
import 'package:app/services/ibadat_store.dart';
import 'package:app/services/links.dart' as links;
import 'package:app/state/app_state.dart';
import 'package:app/utils/expenses.dart';
import 'package:app/screens/auth_sheet.dart';
import 'package:app/theme.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;

import 'dart:io';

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
  Future<FakeServer> boot(
    WidgetTester tester, {
    Size size = const Size(412, 1400),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      appState.stopTicker();
      tester.view.reset();
    });
    SharedPreferences.setMockInitialValues({'notifAsked': true});
    await appState.loadSettings();
    return FakeServer();
  }

  Future<void> start(WidgetTester tester) async {
    await tester.pumpWidget(const TodoApp());
    appState.start();
    await settle(tester, 2500);
  }

  bool titleFocused(WidgetTester tester) => tester
      .widget<EditableText>(find.byType(EditableText).first)
      .focusNode
      .hasFocus;

  group('forms', () {
    testWidgets('choosing from a dropdown does not bring the keyboard back', (
      tester,
    ) async {
      final server = await boot(tester);
      await http.runWithClient(() async {
        await start(tester);
        await tester.tap(find.text('New task'));
        await settle(tester, 800);
        expect(titleFocused(tester), isTrue);
        await tester.enterText(find.byType(TextField).first, 'Buy rice');
        await tester.tap(find.text('Repeat'));
        await settle(tester, 600);
        await tester.tap(find.text('Every day').last);
        await settle(tester, 600);
        expect(titleFocused(tester), isFalse);
      }, () => server.client());
    });
    testWidgets('typed text: Back asks before closing, Keep editing keeps it', (
      tester,
    ) async {
      final server = await boot(tester);
      await http.runWithClient(() async {
        await start(tester);
        await tester.tap(find.text('New task'));
        await settle(tester, 800);
        await tester.enterText(find.byType(TextField).first, 'Buy rice');
        await tester.pump();
        final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
        await nav.maybePop();
        await settle(tester, 600);
        expect(find.text('Discard what you typed?'), findsOneWidget);
        await tester.tap(find.text('Keep editing'));
        await settle(tester, 600);
        expect(find.text('Buy rice'), findsOneWidget);
        // a swipe down on the sheet asks too
        await tester.drag(
          find.byKey(const ValueKey('sheet-handle')),
          const Offset(0, 300),
        );
        await settle(tester, 600);
        expect(find.text('Discard what you typed?'), findsOneWidget);
        await tester.tap(find.text('Discard'));
        await settle(tester, 800);
        expect(find.text('Buy rice'), findsNothing);
        expect(find.text('Save task'), findsNothing);
        expect(server.tasks, isEmpty);
      }, () => server.client());
    });

    testWidgets('nothing typed: Back closes without asking', (tester) async {
      final server = await boot(tester);
      await http.runWithClient(() async {
        await start(tester);
        await tester.tap(find.text('New task'));
        await settle(tester, 800);
        final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
        await nav.maybePop();
        await settle(tester, 800);
        expect(find.text('Discard what you typed?'), findsNothing);
        expect(find.text('Save task'), findsNothing);
      }, () => server.client());
    });

    testWidgets('a failed save leaves the keyboard down', (tester) async {
      final server = await boot(tester);
      await http.runWithClient(() async {
        await start(tester);
        await tester.tap(find.text('New task'));
        await settle(tester, 800);
        expect(titleFocused(tester), isTrue);
        await tester.ensureVisible(find.text('Save task'));
        await tester.tap(find.text('Save task'));
        await settle(tester, 600);
        expect(find.text('Give your task a name'), findsOneWidget);
        expect(titleFocused(tester), isFalse);
      }, () => server.client());
    });
  });

  group('Back button', () {
    testWidgets('on another tab goes to Today first, then leaves', (
      tester,
    ) async {
      final server = await boot(tester);
      await http.runWithClient(() async {
        await start(tester);
        await tester.tap(find.text('Settings').last);
        await settle(tester, 900);
        final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
        expect(await nav.maybePop(), isTrue); // handled: back to Today
        await settle(tester, 900);
        expect(find.text('New task'), findsOneWidget);
        expect(find.byKey(const ValueKey(0)), findsWidgets); // Today title
        // on Today the route may pop (the app closes as before)
        final route = ModalRoute.of(tester.element(find.text('New task')))!;
        expect(route.popDisposition, RoutePopDisposition.bubble);
      }, () => server.client());
    });
  });

  group('small screens', () {
    testWidgets('below 400dp the mic sits inside the New task button', (
      tester,
    ) async {
      final server = await boot(tester, size: const Size(360, 740));
      await http.runWithClient(() async {
        await start(tester);
        expect(find.byKey(const ValueKey('narrow-fab')), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('narrow-fab')),
            matching: find.byKey(const ValueKey('voice-fab')),
          ),
          findsOneWidget,
        );
        await tester.tap(find.text('New task'));
        await settle(tester, 800);
        expect(find.text('Save task'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }, () => server.client());
    });

    testWidgets('wide phones keep the two buttons', (tester) async {
      final server = await boot(tester);
      await http.runWithClient(() async {
        await start(tester);
        expect(find.byKey(const ValueKey('narrow-fab')), findsNothing);
        expect(find.byKey(const ValueKey('voice-fab')), findsOneWidget);
      }, () => server.client());
    });

    testWidgets(
      'Today date chips wrap instead of cutting off (Bangla, 320dp, ×1.3)',
      (tester) async {
        final server = await boot(tester, size: const Size(320, 900));
        appLang.value = AppLang.bn;
        addTearDown(() => appLang.value = AppLang.en);
        tester.platformDispatcher.textScaleFactorTestValue = 1.3;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await http.runWithClient(() async {
          await start(tester);
          final line = find.byKey(const ValueKey('calendar-line'));
          expect(line, findsOneWidget);
          final p = tester.renderObject<RenderParagraph>(line);
          expect(p.didExceedMaxLines, isFalse);
          expect(p.size.width, lessThanOrEqualTo(320));
          expect(tester.takeException(), isNull);
        }, () => server.client());
      },
    );

    for (final signUp in [true, false]) {
      testWidgets(
        'sign-${signUp ? 'up' : 'in'} sheet scrolls to its last button at 720x1280 ×1.3 text',
        (tester) async {
          tester.view.physicalSize = const Size(720, 1280);
          tester.view.devicePixelRatio = 2;
          // a 3-button navigation bar (48dp) under the sheet
          tester.view.padding = const FakeViewPadding(bottom: 96);
          tester.view.viewPadding = const FakeViewPadding(bottom: 96);
          addTearDown(tester.view.reset);
          appLang.value = AppLang.bn;
          addTearDown(() => appLang.value = AppLang.en);
          await tester.pumpWidget(
            MaterialApp(
              theme: buildTheme(Brightness.light),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(1.3)),
                child: child!,
              ),
              home: Scaffold(
                body: Builder(
                  builder: (context) => Center(
                    child: TextButton(
                      onPressed: () => showAuthSheet(context, signUp: signUp),
                      child: const Text('open'),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.tap(find.text('open'));
          await settle(tester, 800);
          final last = find.text(
            signUp ? 'আমার আগে থেকেই অ্যাকাউন্ট আছে' : 'নতুন অ্যাকাউন্ট খুলুন',
          );
          await tester.scrollUntilVisible(
            last,
            200,
            scrollable: find.byType(Scrollable).last,
          );
          await settle(tester, 300);
          final r = tester.getRect(
            find.ancestor(of: last, matching: find.byType(TextButton)),
          );
          expect(r.bottom, lessThanOrEqualTo(640 - 48));
          expect(r.top, greaterThanOrEqualTo(0));
          expect(tester.takeException(), isNull);
        },
      );
    }
  });

  group('wording and numbers', () {
    tearDown(() => appLang.value = AppLang.en);

    test('names join their Bangla case endings without a hyphen', () {
      expect(bnObject('মিজান'), 'মিজানকে');
      expect(bnPossessive('মিজান'), 'মিজানের');
      expect(bnPossessive('কাসেম'), 'কাসেমের');
      expect(bnPossessive('এশা'), 'এশার');
      expect(bnPossessive('রুমি'), 'রুমির');
      expect(bnPossessive('মিয়া'), 'মিয়ার');
      expect(bnPossessive('মাহমুদ আলী'), 'মাহমুদ আলীর');
      expect(bnPossessive('Kasem'), 'Kasem-এর');
      expect(bnObject('Kasem'), 'Kasem-কে');
      expect(bnPossessive('রুম ২'), 'রুম ২-এর');
    });

    test('amount fields take digits only (English or Bangla)', () {
      TextEditingValue v(String t) => TextEditingValue(text: t);
      String f(String t) => amountDigitsOnly.formatEditUpdate(v(''), v(t)).text;
      expect(f('12.50'), '1250');
      expect(f('-300'), '300');
      expect(f('১২০০'), '১২০০');
      expect(parseAmount('১২০০'), 1200);
    });

    test('no network vs. server not answering', () {
      appLang.value = AppLang.bn;
      expect(
        networkErrorMessage(
          'ClientException with SocketException: Failed host lookup: api.x',
        ),
        'ইন্টারনেট সংযোগ নেই',
      );
      expect(
        networkErrorMessage(
          'SocketException: Network is unreachable (OS Error: errno = 101)',
        ),
        'ইন্টারনেট সংযোগ নেই',
      );
      expect(
        networkErrorMessage('TimeoutException after 0:00:15'),
        'ইন্টারনেট বা সার্ভারে সংযোগ হচ্ছে না',
      );
      appLang.value = AppLang.en;
      expect(
        networkErrorMessage('Failed host lookup'),
        'No internet connection',
      );
    });

    test('the remaining English server messages read in Bangla', () {
      appLang.value = AppLang.bn;
      final cases = {
        'Old password does not match': 'এখনকার পাসওয়ার্ড মেলেনি',
        'Too many codes today. Please try again tomorrow.':
            'আজ অনেকবার কোড চাওয়া হয়েছে। আগামীকাল আবার চেষ্টা করুন।',
        'Create an account first to set a password.':
            'পাসওয়ার্ড দিতে আগে অ্যাকাউন্ট খুলুন।',
        'Please wait 42 seconds before asking for another code.':
            'নতুন কোড চাইতে ৪২ সেকেন্ড অপেক্ষা করুন।',
        'This sign-up has expired. Please start again.':
            'সাইন-আপের মেয়াদ শেষ হয়ে গেছে। আবার শুরু করুন।',
        'Name is too long': 'নাম অনেক বড় হয়ে গেছে',
        'Password is too long': 'পাসওয়ার্ড অনেক বড় হয়ে গেছে',
        'Amount must be a number': 'পরিমাণ সংখ্যায় লিখুন',
        'Invalid date': 'তারিখ সঠিক নয়',
      };
      cases.forEach((en, bn) {
        expect(localizeServerMessage(en), bn, reason: en);
        expect(localizeAuthError(en), bn, reason: 'auth: $en');
      });
      appLang.value = AppLang.en;
      // English keeps the server's own sentence (not "code expired")
      expect(
        localizeAuthError('Too many codes today. Please try again tomorrow.'),
        'Too many codes today. Please try again tomorrow.',
      );
    });

    test('Qibla: a full turn reads 0°, not 360.0°', () {
      appLang.value = AppLang.bn;
      expect(qiblaDegLabel(359.97), '০°');
      expect(qiblaDegLabel(360), '০°');
      expect(qiblaDegLabel(277.62), '২৭৭.৬°');
      appLang.value = AppLang.en;
      expect(qiblaDegLabel(90), '90.0°');
    });

    test('export and share files are named gochano-life-…', () {
      expect(
        links.exportFileName(DateTime(2026, 12, 22)),
        'gochano-life-export-2026-12-22.json',
      );
    });

    testWidgets('expense edit sheet shows the amount in Bangla digits', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(412, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      appLang.value = AppLang.bn;
      SharedPreferences.setMockInitialValues({});
      final server = FakeServer();
      final now = DateTime.now();
      server.expenses.add({
        'id': 'e1',
        'amount': 1200,
        'category': 'bazar',
        'note': null,
        'spentOn': DateTime(
          now.year,
          now.month,
          now.day,
          9,
        ).toUtc().toIso8601String(),
      });
      await http.runWithClient(() async {
        await tester.pumpWidget(
          MaterialApp(
            theme: buildTheme(Brightness.light),
            home: const ExpensesScreen(),
          ),
        );
        await tester.pump(const Duration(milliseconds: 600));
        await tester.tap(find.byKey(const ValueKey('expense-e1')));
        await settle(tester, 600);
        final field = find.byKey(const ValueKey('expense-amount'));
        expect(tester.widget<TextField>(field).controller!.text, '১২০০');
        await tester.enterText(field, '১৫০০.৫');
        await tester.pump();
        expect(tester.widget<TextField>(field).controller!.text, '১৫০০৫');
        await tester.enterText(field, '১৫০০');
        await tester.tap(find.byKey(const ValueKey('expense-save')));
        await settle(tester, 800);
        expect(server.expenses.single['amount'], 1500);
      }, server.client);
    });

    testWidgets('a one-line dua of the day sits on the right', (t) async {
      final content = IbadatContent.parse(
        File(kIbadatAsset).readAsStringSync(),
      );
      SharedPreferences.setMockInitialValues({});
      IbadatStore.instance = IbadatStore(
        clock: () => DateTime(2026, 12, 21, 10),
      );
      IbadatContent.setForTest(content);
      addTearDown(() => IbadatStore.instance = IbadatStore());
      t.view.physicalSize = const Size(412, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: const IbadatScreen(),
        ),
      );
      await settle(t, 800);
      final arabic = find.byKey(const ValueKey('ibadat-dua-of-day-arabic'));
      if (arabic.evaluate().isEmpty) {
        await t.scrollUntilVisible(
          arabic,
          200,
          scrollable: find.byType(Scrollable).last,
        );
      }
      final text = t.widget<Text>(
        find.descendant(of: arabic, matching: find.byType(Text)),
      );
      expect(text.textAlign, TextAlign.right);
      final card = t.getRect(find.byKey(const ValueKey('ibadat-dua-of-day')));
      final r = t.getRect(arabic);
      // the text box spans the card (minus padding), so short text lands at its right edge
      expect(r.width, greaterThan(card.width - 40));
      expect(t.takeException(), isNull);
    });
  });

  group('delete account', () {
    testWidgets(
      'Bangla: "মুছুন" confirms; then a clear toast and Settings back at the top',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1;
        appState.resetForTest();
        addTearDown(() {
          appState.resetForTest();
          appLang.value = AppLang.en;
          tester.view.reset();
        });
        SharedPreferences.setMockInitialValues({'notifAsked': true});
        appLang.value = AppLang.bn;
        final server = FakeServer()..addTask('গাছে পানি দেওয়া');
        await http.runWithClient(() async {
          await tester.pumpWidget(const TodoApp());
          appState.start();
          await settle(tester, 2500);
          await tester.tap(find.text('সেটিংস').last);
          await settle(tester, 1200);
          final row = find.text('আমার সব ডাটা মুছুন');
          await tester.scrollUntilVisible(
            row,
            200,
            scrollable: find.byType(Scrollable).last,
          );
          await Scrollable.ensureVisible(tester.element(row), alignment: 0.5);
          await settle(tester, 300);
          expect(
            find.textContaining('হিসাব ও ধার-দেনার একটি JSON কপি'),
            findsOneWidget,
          );
          await tester.tap(row);
          await settle(tester, 600);
          expect(find.textContaining('হিসাব ও ধার-দেনা'), findsWidgets);
          final btn = find.widgetWithText(FilledButton, 'সব মুছে ফেলুন');
          expect(tester.widget<FilledButton>(btn).onPressed, isNull);
          await tester.enterText(find.byType(TextField).last, 'মুছুন');
          await settle(tester, 200);
          expect(tester.widget<FilledButton>(btn).onPressed, isNotNull);
          await tester.tap(btn);
          await settle(tester, 2500);
          expect(server.requests, contains('DELETE /user/me'));
          expect(find.text('সব মুছে ফেলা হয়েছে'), findsOneWidget);
          final list = tester.state<ScrollableState>(
            find.descendant(
              of: find.byKey(const ValueKey('settings-list')),
              matching: find.byType(Scrollable),
            ),
          );
          expect(list.position.pixels, 0);
          expect(tester.takeException(), isNull);
        }, server.client);
      },
    );
  });
}

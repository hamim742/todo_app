import 'package:app/l10n/lang.dart';
import 'package:app/main.dart';
import 'package:app/screens/goals_view.dart';
import 'package:app/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_backend.dart';
import 'goals_view_test.dart' show openGoals, settle;

/// The Goals page matches the website (wording, achieved styling, ring, hero) — P0-22.
void main() {
  final now = DateTime.now();
  DateTime inDays(int d) => DateTime(now.year, now.month, now.day + d, 12);

  tearDown(() => appLang.value = AppLang.en);

  testWidgets(
    'achieved goal: aqua-tinted card, solid blue badge, ring still shows the percentage',
    (tester) async {
      final server = FakeServer()
        ..addGoal('Read 12 books', completed: 2)
        ..addGoal('Learn Flutter', completed: 1, pending: 1);
      await openGoals(tester, server, () async {
        // the ring shows 100%, not a trophy (as on the website)
        expect(
          find.descendant(
            of: find.byType(GoalRing),
            matching: find.text('100%'),
          ),
          findsOneWidget,
        );
        // trophy sits in the "Achieved" badge, which is a solid blue pill
        final badge = find.ancestor(
          of: find.text('Achieved').last,
          matching: find.byType(Container),
        );
        final deco =
            tester.widget<Container>(badge.first).decoration as BoxDecoration;
        expect(deco.color, AppColors.blue);
        expect(find.byIcon(Icons.emoji_events_rounded), findsWidgets);

        // the achieved card carries an aqua tint
        final card = tester.widget<Container>(
          find
              .ancestor(
                of: find.text('Read 12 books'),
                matching: find.byType(Container),
              )
              .last,
        );
        final cardDeco = card.decoration as BoxDecoration;
        expect(
          (cardDeco.color!.b * 255).round(),
          greaterThan((cardDeco.color!.r * 255).round()),
          reason: 'an aqua / blue tint, not grey',
        );
        expect(tester.takeException(), isNull);
      });
    },
  );

  testWidgets('the ring has a screen-reader label', (tester) async {
    final server = FakeServer()..addGoal('Half way', completed: 1, pending: 1);
    await openGoals(tester, server, () async {
      final handle = tester.ensureSemantics();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.bySemanticsLabel(RegExp('50% complete')), findsWidgets);
      handle.dispose();
    });
  });

  testWidgets('hero shows the "Your goals" caption above the headline', (
    tester,
  ) async {
    final server = FakeServer()..addGoal('One', pending: 1);
    await openGoals(tester, server, () async {
      expect(find.text('Your goals'), findsOneWidget);
      expect(find.text('1 goal · 1 in progress'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Your goals')).dy,
        lessThan(tester.getTopLeft(find.text('1 goal · 1 in progress')).dy),
      );
    });
  });

  testWidgets('deadline wording matches the website, in Bangla too', (
    tester,
  ) async {
    final server = FakeServer()
      ..addGoal('Soon', target: inDays(1), pending: 1)
      ..addGoal('Far', target: inDays(30), pending: 1)
      ..addGoal('Late', target: inDays(-1), missed: 1)
      ..addGoal('Today', target: inDays(0), pending: 1);
    await openGoals(tester, server, () async {
      expect(find.textContaining('1 day left'), findsOneWidget);
      expect(find.textContaining('30 days left'), findsOneWidget);
      expect(find.textContaining('1 day overdue'), findsOneWidget);
      expect(find.textContaining('Due today'), findsOneWidget);

      await appState.setUiLanguage(AppLang.bn);
      await settle(tester, 600);
      expect(find.textContaining('আর ১ দিন বাকি'), findsOneWidget);
      expect(find.textContaining('আর ৩০ দিন বাকি'), findsOneWidget);
      expect(find.textContaining('১ দিন পেরিয়ে গেছে'), findsOneWidget);
      expect(find.textContaining('আজ শেষ দিন'), findsOneWidget);
      expect(find.text('আপনার লক্ষ্য'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('empty state and the form use the website wording', (
    tester,
  ) async {
    final server = FakeServer();
    await openGoals(tester, server, () async {
      expect(find.text('Set a goal you care about'), findsOneWidget);
      expect(
        find.text(
          'Goals group related tasks and show how far along you are. Try one of these:',
        ),
        findsOneWidget,
      );
      for (final e in [
        'Finish my course',
        'Read 12 books',
        'Launch my app',
        'Exercise 3 times a week',
      ]) {
        expect(find.text(e), findsOneWidget);
      }
      await tester.tap(find.text('New goal').last);
      await settle(tester, 700);
      expect(find.text('Target date (optional)'), findsOneWidget);
      expect(find.text('What do you want to achieve?'), findsOneWidget);
    });
  });

  testWidgets(
    'deleting a goal asks with the website wording and shows a busy state',
    (tester) async {
      final server = FakeServer()..addGoal('Dream', pending: 1);
      await openGoals(tester, server, () async {
        await tester.tap(find.byTooltip('Goal options'));
        await settle(tester, 400);
        await tester.tap(find.text('Delete goal'));
        await settle(tester, 600);
        expect(find.text('Delete this goal?'), findsOneWidget);
        expect(
          find.text(
            '“Dream” will be removed. Its tasks are kept and just lose the link to the goal.',
          ),
          findsOneWidget,
        );
        await tester.tap(find.widgetWithText(FilledButton, 'Delete goal'));
        await tester.pump(const Duration(milliseconds: 50));
        await settle(tester, 1500);
        expect(find.text('Dream'), findsNothing);
        expect(find.text('Goal deleted'), findsOneWidget);
      });
    },
  );

  testWidgets(
    'the Goals page uses only palette colours (no green) in light and dark',
    (tester) async {
      for (final dark in [false, true]) {
        tester.view.physicalSize = const Size(412, 1800);
        tester.view.devicePixelRatio = 1;
        appState.resetForTest();
        SharedPreferences.setMockInitialValues({
          'notifAsked': true,
          'themeMode': dark ? 'dark' : 'light',
        });
        await appState.loadSettings();
        final server = FakeServer()
          ..addGoal('Done one', completed: 2)
          ..addGoal('Going', target: inDays(10), completed: 1, pending: 1)
          ..addGoal('Late', target: inDays(-3), missed: 2);
        await http.runWithClient(() async {
          await tester.pumpWidget(const TodoApp());
          appState.start();
          await settle(tester, 2500);
          await tester.tap(find.text('Goals').last);
          await settle(tester, 1500);
          // every Container / DecoratedBox colour on the page: no pixel-level green
          void check(Color? c, String where) {
            if (c == null || c.a == 0) return;
            final hsv = HSVColor.fromColor(c);
            final green =
                hsv.hue >= 70 &&
                hsv.hue <= 170 &&
                hsv.saturation > 0.12 &&
                hsv.value > 0.15;
            expect(green, isFalse, reason: 'green-ish $c ($where, dark=$dark)');
          }

          for (final w in tester.widgetList<Container>(
            find.byType(Container),
          )) {
            final d = w.decoration;
            if (d is BoxDecoration) {
              check(d.color, 'Container');
              for (final c in d.gradient?.colors ?? const <Color>[]) {
                check(c, 'gradient');
              }
            }
            check(w.color, 'Container.color');
          }
          for (final w in tester.widgetList<Icon>(find.byType(Icon))) {
            check(w.color, 'Icon');
          }
          expect(tester.takeException(), isNull);
        }, server.client);
        appState.stopTicker();
        appState.resetForTest();
        tester.view.reset();
      }
    },
  );
}

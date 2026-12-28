import 'package:app/main.dart';
import 'package:app/theme.dart';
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

/// Boots the real app against a fake server and opens the Goals tab.
Future<void> openGoals(
  WidgetTester tester,
  FakeServer server,
  Future<void> Function() body,
) async {
  tester.view.physicalSize = const Size(
    412,
    1800,
  ); // tall, so the lazy list builds every card
  tester.view.devicePixelRatio = 1;
  addTearDown(() {
    appState.stopTicker();
    tester.view.reset();
  });
  SharedPreferences.setMockInitialValues({'notifAsked': true});
  await http.runWithClient(() async {
    await tester.pumpWidget(const TodoApp());
    appState.start();
    await settle(tester, 2500);
    await tester.tap(find.text('Goals').last);
    await settle(tester, 1500);
    expect(tester.takeException(), isNull);
    await body();
  }, server.client);
}

Future<void> openMenu(
  WidgetTester tester,
  String goalTitle,
  String item,
) async {
  final card = find
      .ancestor(of: find.text(goalTitle), matching: find.byType(Container))
      .first;
  final menu = find
      .descendant(
        of: find.ancestor(of: card, matching: find.byType(Column)).first,
        matching: find.byTooltip('Goal options'),
      )
      .first;
  await tester.ensureVisible(menu);
  await tester.tap(menu);
  await settle(tester, 500);
  await tester.tap(find.text(item));
  await settle(tester, 700);
}

void main() {
  final now = DateTime.now();
  DateTime inDays(int d) => DateTime(now.year, now.month, now.day + d, 12);

  testWidgets('hero numbers, sections, deadline chips and stats', (
    tester,
  ) async {
    final server = FakeServer()
      ..addGoal(
        'Learn Flutter',
        target: inDays(30),
        completed: 2,
        pending: 2,
      ) // 50%
      ..addGoal('Ship the app', target: inDays(-2), missed: 1) // 0%, overdue
      ..addGoal('Read 12 books', completed: 2); // achieved
    await openGoals(tester, server, () async {
      // hero: 3 goals, 2 in progress, average of (50 + 0) / 2 = 25
      expect(find.text('3 goals · 2 in progress'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('hero-ring')),
          matching: find.text('25%'),
        ),
        findsOneWidget,
      );
      expect(find.text('4 tasks done'), findsOneWidget); // 2 + 0 + 2
      expect(find.text('2 pending'), findsWidgets);
      expect(find.text('1 missed'), findsWidgets);

      // sections: In progress comes before Achieved
      expect(find.text('In progress'), findsOneWidget);
      expect(find.text('Achieved'), findsWidgets);
      expect(
        tester.getTopLeft(find.text('In progress')).dy,
        lessThan(tester.getTopLeft(find.text('Read 12 books')).dy),
      );

      // in progress sorted by nearest target first: the overdue one before the 30-day one
      expect(
        tester.getTopLeft(find.text('Ship the app')).dy,
        lessThan(tester.getTopLeft(find.text('Learn Flutter')).dy),
      );

      expect(find.textContaining('30 days left'), findsOneWidget);
      expect(find.textContaining('2 days overdue'), findsOneWidget);
      expect(
        find.text('No target date'),
        findsNothing,
        reason: 'the achieved goal shows its Achieved chip instead',
      );
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('hero hides the missed chip when nothing is missed', (
    tester,
  ) async {
    final server = FakeServer()..addGoal('Only goal', completed: 1, pending: 1);
    await openGoals(tester, server, () async {
      expect(find.text('1 goal · 1 in progress'), findsOneWidget);
      expect(find.text('1 task done'), findsOneWidget);
      // nothing missed: no "missed" pill in the hero and no "0 missed" chip on the card
      expect(find.text('0 missed'), findsNothing);
      expect(find.text('1 missed'), findsNothing);
    });
  });

  testWidgets(
    'empty state: example chips open the New goal dialog prefilled, and saving adds the goal',
    (tester) async {
      final server = FakeServer();
      await openGoals(tester, server, () async {
        expect(find.text('Set your first goal'), findsOneWidget);
        expect(find.text('Set a goal you care about'), findsOneWidget);
        for (final e in [
          'Finish my course',
          'Read 12 books',
          'Launch my app',
          'Exercise 3 times a week',
        ]) {
          expect(find.text(e), findsOneWidget, reason: e);
        }

        await tester.tap(find.text('Read 12 books'));
        await settle(tester, 800);
        expect(
          find.text('New goal'),
          findsWidgets,
        ); // dialog title (the FAB label is another)
        final field = tester.widget<TextField>(find.byType(TextField).first);
        expect(field.controller!.text, 'Read 12 books');

        await tester.tap(find.text('Add goal'));
        await settle(tester, 1500);
        expect(server.requests, contains('POST /goals'));
        expect(server.bodies['POST /goals']!['title'], 'Read 12 books');
        expect(find.text('Read 12 books'), findsOneWidget);
        expect(find.text('Set a goal you care about'), findsNothing);
        expect(find.text('1 goal · 1 in progress'), findsOneWidget);
      });
    },
  );

  testWidgets('the New goal button still opens the dialog', (tester) async {
    final server = FakeServer()..addGoal('Existing', pending: 1);
    await openGoals(tester, server, () async {
      await tester.tap(find.byType(FloatingActionButton));
      await settle(tester, 800);
      expect(find.text('Add goal'), findsOneWidget);
      expect(find.text('Target date (optional)'), findsOneWidget);
      for (final chip in ['No date', 'In 1 month', 'In 3 months', 'Pick…']) {
        expect(find.text(chip), findsOneWidget, reason: chip);
      }
      // required title
      await tester.tap(find.text('Add goal'));
      await settle(tester, 400);
      expect(find.text('Give your goal a name'), findsOneWidget);
      expect(server.requests, isNot(contains('POST /goals')));
    });
  });

  testWidgets(
    'edit: prefilled dialog, saves name + target date, shows it at once',
    (tester) async {
      final server = FakeServer()
        ..addGoal('Dream', target: inDays(30), completed: 1, pending: 1);
      await openGoals(tester, server, () async {
        await openMenu(tester, 'Dream', 'Edit goal');
        expect(find.text('Edit goal'), findsOneWidget);
        expect(find.text('Save changes'), findsOneWidget);
        final field = tester.widget<TextField>(find.byType(TextField).first);
        expect(field.controller!.text, 'Dream');

        await tester.enterText(find.byType(TextField).first, 'Big Dream');
        await tester.tap(find.text('No date'));
        await settle(tester, 300);
        await tester.tap(find.text('Save changes'));
        await settle(tester, 1500);

        expect(server.requests, contains('PATCH /goals/goal0'));
        expect(server.bodies['PATCH /goals/goal0'], {
          'title': 'Big Dream',
          'targetDate': null,
        });
        expect(find.text('Big Dream'), findsOneWidget);
        expect(find.text('Dream'), findsNothing);
        expect(find.text('No target date'), findsOneWidget);
        expect(find.text('Goal updated'), findsOneWidget);
      });
    },
  );

  testWidgets(
    'edit that the server refuses: error stays in the dialog and the list keeps the old name',
    (tester) async {
      final server = FakeServer()
        ..failGoalPatch = true
        ..addGoal('Dream', pending: 1);
      await openGoals(tester, server, () async {
        await openMenu(tester, 'Dream', 'Edit goal');
        await tester.enterText(find.byType(TextField).first, 'Renamed');
        await tester.tap(find.text('Save changes'));
        await settle(tester, 1500);
        expect(find.text('Could not save the goal'), findsOneWidget);
        expect(
          find.text('Save changes'),
          findsOneWidget,
          reason: 'dialog stays open',
        );
        expect(appState.goals.single.title, 'Dream', reason: 'rolled back');
      });
    },
  );

  testWidgets('delete asks first: cancel keeps the goal, confirm removes it', (
    tester,
  ) async {
    final server = FakeServer()..addGoal('Dream', pending: 1);
    await openGoals(tester, server, () async {
      await openMenu(tester, 'Dream', 'Delete goal');
      expect(find.text('Delete this goal?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await settle(tester, 600);
      expect(find.text('Dream'), findsOneWidget);
      expect(server.requests, isNot(contains('DELETE /goals/goal0')));

      await openMenu(tester, 'Dream', 'Delete goal');
      await tester.tap(find.widgetWithText(FilledButton, 'Delete goal'));
      await settle(tester, 1500);
      expect(server.requests, contains('DELETE /goals/goal0'));
      expect(find.text('Dream'), findsNothing);
      expect(find.text('Set your first goal'), findsOneWidget);
    });
  });

  testWidgets(
    '"Add task" opens the New-task sheet with this goal preselected',
    (tester) async {
      final server = FakeServer()
        ..addGoal('Other goal', pending: 1)
        ..addGoal('Dream', pending: 1);
      await openGoals(tester, server, () async {
        final addButtons = find.text('Add task');
        expect(addButtons, findsNWidgets(2));
        // the second card is 'Dream'
        await tester.ensureVisible(addButtons.last);
        await tester.tap(addButtons.last);
        await settle(tester, 900);
        expect(find.text('New task'), findsWidgets);
        final dropdown = find.byType(DropdownButtonFormField<String?>);
        await tester.ensureVisible(dropdown);
        expect(
          find.descendant(of: dropdown, matching: find.text('Dream')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: dropdown, matching: find.text('Other goal')),
          findsNothing,
        );
      });
    },
  );

  testWidgets('works in dark mode without overflow at 360 dp', (tester) async {
    final server = FakeServer()
      ..addGoal(
        'A rather long goal title that should wrap onto two lines and then cut off nicely',
        target: inDays(1),
        completed: 3,
        pending: 4,
        missed: 2,
      )
      ..addGoal('Done one', completed: 2);
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      appState.stopTicker();
      tester.view.reset();
    });
    // dark is a choice in Settings; a new install is light whatever the phone uses
    appState.themeMode.value = ThemeMode.dark;
    addTearDown(() => appState.themeMode.value = ThemeMode.light);
    SharedPreferences.setMockInitialValues({'notifAsked': true});
    await http.runWithClient(() async {
      await tester.pumpWidget(const TodoApp());
      appState.start();
      await settle(tester, 2500);
      await tester.tap(find.text('Goals').last);
      await settle(tester, 1500);
      expect(tester.takeException(), isNull);
      expect(find.textContaining('1 day left'), findsOneWidget);
      expect(
        Theme.of(tester.element(find.byType(Scaffold).first)).brightness,
        Brightness.dark,
      );
    }, server.client);
  });

  test('the palette has no green and no code asks for one', () {
    // AppColors.green is gone; "done / success / progress" are blue/sky.
    expect(AppColors.done(Brightness.light), AppColors.blue);
    expect(AppColors.done(Brightness.dark), AppColors.sky);
    final (lightBg, lightFg) = AppColors.softPill(Brightness.light);
    final (darkBg, darkFg) = AppColors.softPill(Brightness.dark);
    expect((lightBg, lightFg), (AppColors.aquaSoft, AppColors.blue));
    expect((darkBg, darkFg), (AppColors.navy, AppColors.aqua));
  });

  testWidgets('tapping a goal opens its page with every task and progress', (
    tester,
  ) async {
    final server = FakeServer();
    final goal = server.addGoal(
      'Quran in Ramadan',
      target: inDays(60),
      completed: 1,
      pending: 2,
    );
    final id = goal['id'] as String;
    server
      ..addTask('Read Juz 1', goalId: id, done: true)
      ..addTask('Read Juz 2', goalId: id, due: inDays(1))
      ..addTask('Read Juz 3', goalId: id, due: inDays(2))
      ..addTask('Buy groceries'); // not part of the goal
    await openGoals(tester, server, () async {
      await tester.tap(find.byKey(ValueKey('goal-open-$id')));
      await settle(tester, 1200);

      // the detail page: title, overall progress and counts
      expect(find.byKey(const ValueKey('goal-detail-title')), findsOneWidget);
      expect(find.text('1 of 3 tasks done'), findsOneWidget);
      expect(find.text('33%'), findsWidgets);

      // all of the goal's tasks, grouped; other tasks are not shown
      expect(find.text('To do'), findsWidgets);
      expect(find.text('Done'), findsWidgets);
      expect(find.text('Read Juz 1'), findsOneWidget);
      expect(find.text('Read Juz 2'), findsOneWidget);
      expect(find.text('Read Juz 3'), findsOneWidget);
      expect(find.text('Buy groceries'), findsNothing);

      // can add a task straight from here
      expect(find.byKey(const ValueKey('goal-detail-add')), findsOneWidget);

      // back to the list
      await tester.pageBack();
      await settle(tester, 800);
      expect(find.byKey(ValueKey('goal-open-$id')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('a goal with no tasks shows a prompt to add the first one', (
    tester,
  ) async {
    final server = FakeServer();
    final id = server.addGoal('Launch my app')['id'] as String;
    await openGoals(tester, server, () async {
      await tester.tap(find.byKey(ValueKey('goal-open-$id')));
      await settle(tester, 1200);
      expect(find.text('Add the first task for this goal'), findsOneWidget);
      expect(find.text('No tasks yet'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}

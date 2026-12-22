import 'package:app/main.dart';
import 'package:app/models/models.dart';
import 'package:app/screens/task_form.dart';
import 'package:app/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> pumpFor(WidgetTester t, [int ms = 500]) async {
  for (var i = 0; i < ms ~/ 100; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

String titleText(WidgetTester t) =>
    t.widget<TextField>(find.byType(TextField).first).controller!.text;
bool chipSelected(WidgetTester t, String label) =>
    t.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, label)).selected;

final chip = find.byKey(const ValueKey('smart-fill'));

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({'notifAsked': true});
    appState.resetForTest();
    // the form's default time is "now + 1 hour": pin it to 10 AM so a late-night run doesn't land on tomorrow
    taskFormNow = () {
      final n = DateTime.now();
      return DateTime(n.year, n.month, n.day, 10);
    };
  });
  tearDown(() => taskFormNow = DateTime.now);

  Future<void> openForm(WidgetTester tester, {Task? task}) async {
    tester.view.physicalSize = const Size(412, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Scaffold(
          body: Builder(
            builder: (c) => Center(
              child: ElevatedButton(
                onPressed: () => showTaskForm(c, task: task),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await pumpFor(tester, 800);
  }

  DateTime tomorrowAt(int h, int m) {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day + 1, h, m);
  }

  group('Fill from text', () {
    testWidgets(
      'typing a sentence with a date/time offers a chip (after the ~400 ms debounce) and never applies it by itself',
      (tester) async {
        await openForm(tester);
        await tester.enterText(
          find.byType(TextField).first,
          'Call mom tomorrow at 5 pm',
        );
        await pumpFor(tester, 200);
        expect(chip, findsNothing, reason: 'debounced');
        await pumpFor(tester, 400);
        expect(chip, findsOneWidget);
        expect(find.textContaining('Fill from text: '), findsOneWidget);
        expect(find.textContaining('Tomorrow · 5:00 PM'), findsOneWidget);

        await pumpFor(tester, 2500);
        expect(
          titleText(tester),
          'Call mom tomorrow at 5 pm',
          reason: 'nothing is applied silently',
        );
        expect(chipSelected(tester, 'Tomorrow'), isFalse);
      },
    );

    testWidgets(
      'Apply cleans the title, sets tomorrow 5 PM and flashes; the chip goes away',
      (tester) async {
        await openForm(tester);
        await tester.enterText(
          find.byType(TextField).first,
          'Call mom tomorrow at 5 pm',
        );
        await pumpFor(tester, 700);
        await tester.tap(find.byKey(const ValueKey('smart-fill-apply')));
        await pumpFor(tester, 500);

        expect(titleText(tester), 'Call mom');
        expect(
          find.text(
            DateFormat('EEEE, MMM d · h:mm a').format(tomorrowAt(17, 0)),
          ),
          findsOneWidget,
        );
        expect(chipSelected(tester, 'Tomorrow'), isTrue);
        expect(chip, findsNothing);
        await pumpFor(tester, 2000); // the highlight fades without errors
        expect(
          chip,
          findsNothing,
          reason: 'the cleaned title has nothing left to detect',
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Apply also takes repeat, reminder and priority from the text',
      (tester) async {
        await openForm(tester);
        await tester.enterText(
          find.byType(TextField).first,
          'Urgent: take medicine every day at 9 pm remind me 30 minutes before',
        );
        await pumpFor(tester, 700);
        expect(find.textContaining('Repeats daily'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('smart-fill-apply')));
        await pumpFor(tester, 500);
        expect(titleText(tester), 'Take medicine');
        expect(find.text('Every day'), findsWidgets);
        expect(find.text('30 minutes before'), findsWidgets);
        expect(
          tester
              .widget<SegmentedButton<String>>(
                find.byType(SegmentedButton<String>),
              )
              .selected,
          {'high'},
        );
      },
    );

    testWidgets(
      'dismissing hides it for that text; different text brings it back',
      (tester) async {
        await openForm(tester);
        await tester.enterText(
          find.byType(TextField).first,
          'Call mom tomorrow at 5 pm',
        );
        await pumpFor(tester, 700);
        await tester.tap(find.byKey(const ValueKey('smart-fill-dismiss')));
        await pumpFor(tester, 400);
        expect(chip, findsNothing);
        expect(
          titleText(tester),
          'Call mom tomorrow at 5 pm',
          reason: 'dismiss changes nothing',
        );

        await tester.enterText(
          find.byType(TextField).first,
          'Call mom tomorrow at 5 pm ',
        ); // same text, trailing space
        await pumpFor(tester, 700);
        expect(chip, findsNothing, reason: 'still dismissed for this text');

        await tester.enterText(
          find.byType(TextField).first,
          'Call dad tomorrow at 6 pm',
        );
        await pumpFor(tester, 700);
        expect(chip, findsOneWidget);
        expect(find.textContaining('Tomorrow · 6:00 PM'), findsOneWidget);
      },
    );

    testWidgets(
      'plain text shows nothing; clearing the field removes a visible chip',
      (tester) async {
        await openForm(tester);
        await tester.enterText(find.byType(TextField).first, 'Buy groceries');
        await pumpFor(tester, 800);
        expect(chip, findsNothing);

        await tester.enterText(
          find.byType(TextField).first,
          'Buy groceries tomorrow morning',
        );
        await pumpFor(tester, 700);
        expect(chip, findsOneWidget);
        await tester.enterText(find.byType(TextField).first, '');
        await pumpFor(tester, 400);
        expect(chip, findsNothing);
      },
    );

    testWidgets('works for Bangla text typed or dictated with the keyboard', (
      tester,
    ) async {
      await openForm(tester);
      await tester.enterText(
        find.byType(TextField).first,
        'আগামীকাল বিকাল ৫টায় মাকে ফোন করা',
      );
      await pumpFor(tester, 700);
      expect(chip, findsOneWidget);
      expect(find.textContaining('Tomorrow · 5:00 PM'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('smart-fill-apply')));
      await pumpFor(tester, 500);
      expect(titleText(tester), 'মাকে ফোন করা');
      expect(
        find.text(DateFormat('EEEE, MMM d · h:mm a').format(tomorrowAt(17, 0))),
        findsOneWidget,
      );
    });

    testWidgets(
      'text that is only a date: Apply sets the date and clears the field',
      (tester) async {
        await openForm(tester);
        await tester.enterText(
          find.byType(TextField).first,
          'tomorrow at 5 pm',
        );
        await pumpFor(tester, 700);
        await tester.tap(find.byKey(const ValueKey('smart-fill-apply')));
        await pumpFor(tester, 500);
        expect(titleText(tester), '');
        expect(chipSelected(tester, 'Tomorrow'), isTrue);
      },
    );

    testWidgets('editing an existing task never shows it', (tester) async {
      final t = Task(
        id: 't1',
        title: 'Call mom tomorrow at 5 pm',
        dueAt: DateTime.now().add(const Duration(days: 3)),
        remindBefore: 0,
        priority: 'medium',
        completed: false,
      );
      await openForm(tester, task: t);
      await tester.enterText(
        find.byType(TextField).first,
        'Call mom tomorrow at 6 pm',
      );
      await pumpFor(tester, 900);
      expect(chip, findsNothing);
    });
  });
}

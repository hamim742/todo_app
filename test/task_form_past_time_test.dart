import 'package:app/l10n/lang.dart';
import 'package:app/main.dart';
import 'package:app/screens/task_form.dart';
import 'package:app/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> pumpFor(WidgetTester t, [int ms = 500]) async {
  for (var i = 0; i < ms ~/ 100; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  // pinned: Tuesday 22 Dec 2026, 8:30 PM
  final now = DateTime(2026, 12, 22, 20, 30);

  setUp(() {
    SharedPreferences.setMockInitialValues({'notifAsked': true});
    appState.resetForTest();
    taskFormNow = () => now;
  });
  tearDown(() {
    taskFormNow = DateTime.now;
    appLang.value = AppLang.en;
  });

  Future<void> openForm(WidgetTester tester) async {
    tester.view.physicalSize = const Size(412, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Scaffold(
          body: Builder(
            builder: (c) => Center(
              child: ElevatedButton(
                onPressed: () => showTaskForm(c),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await pumpFor(tester, 800);
    await tester.enterText(find.byType(TextField).first, 'Walk');
    await pumpFor(tester, 600);
  }

  Future<void> chooseRepeat(WidgetTester tester, String label) async {
    await tester.tap(find.byKey(const ValueKey('repeat-none')));
    await pumpFor(tester, 400);
    await tester.tap(find.text(label).last);
    await pumpFor(tester, 400);
  }

  Future<void> save(WidgetTester tester) async {
    final btn = find.text(isBn ? 'কাজ সেভ করুন' : 'Save task');
    await tester.ensureVisible(btn);
    await tester.tap(btn);
    await pumpFor(tester, 800);
  }

  testWidgets(
    'a repeating task whose time today passed starts at its next occurrence',
    (tester) async {
      appLang.value = AppLang.bn;
      await openForm(tester);
      await tester.tap(find.text('সকাল ৯:০০')); // the 9 AM preset, already past
      await pumpFor(tester, 300);
      await chooseRepeat(tester, 'প্রতিদিন');
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('time-note'))).data,
        'আজকের সময় পেরিয়ে গেছে — আগামীকাল সকাল ৯:০০ থেকে শুরু',
      );
      await save(tester);
      expect(find.textContaining('পার হয়ে গেছে'), findsNothing);
      final t = appState.tasks.single;
      expect(t.dueAt, DateTime(2026, 12, 23, 9));
      expect(t.repeat, 'daily');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a one-off past time errors and offers "Same time tomorrow"', (
    tester,
  ) async {
    await openForm(tester);
    await tester.tap(find.text('Morning 9:00 AM'));
    await pumpFor(tester, 300);
    expect(find.byKey(const ValueKey('time-note')), findsNothing);
    await save(tester);
    expect(appState.tasks, isEmpty);
    expect(find.textContaining('already passed'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('same-time-tomorrow')));
    await pumpFor(tester, 300);
    expect(find.textContaining('already passed'), findsNothing);
    await save(tester);
    expect(appState.tasks.single.dueAt, DateTime(2026, 12, 23, 9));
  });

  testWidgets('a night hour picked for today means the coming night', (
    tester,
  ) async {
    appLang.value = AppLang.bn;
    await openForm(tester);
    await tester.tap(find.text('অন্য সময়…'));
    await pumpFor(tester, 600);
    await tester.tap(find.byKey(const ValueKey('part-night')));
    await pumpFor(tester, 200);
    await tester.tap(find.byKey(const ValueKey('hour-1')));
    await tester.tap(find.byKey(const ValueKey('min-0')));
    await pumpFor(tester, 200);
    await tester.tap(find.byKey(const ValueKey('time-done')));
    await pumpFor(tester, 600);
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('time-note'))).data,
      'রাত ১টা মানে আজ রাতের পরের ১টা (আগামীকাল তারিখ)',
    );
    await save(tester);
    expect(appState.tasks.single.dueAt, DateTime(2026, 12, 23, 1));
    expect(tester.takeException(), isNull);
  });
}

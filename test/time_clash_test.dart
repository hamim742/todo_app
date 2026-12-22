import 'package:app/l10n/lang.dart';
import 'package:app/main.dart';
import 'package:app/models/models.dart';
import 'package:app/screens/task_form.dart';
import 'package:app/screens/task_tile.dart';
import 'package:app/theme.dart';
import 'package:app/utils/time_clash.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> pumpFor(WidgetTester t, [int ms = 500]) async {
  for (var i = 0; i < ms ~/ 100; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

Task task(
  String id,
  DateTime due, {
  String title = 'Meeting',
  bool done = false,
  String repeat = 'none',
  int after = 0,
}) => Task(
  id: id,
  title: title,
  dueAt: due,
  remindBefore: 0,
  remindAfter: after,
  priority: 'medium',
  completed: done,
  repeat: repeat,
);

void main() {
  // pinned: Tuesday 22 Dec 2026, 10:00 AM → the form's default time is 11:00 AM
  final now = DateTime(2026, 12, 22, 10);
  final eleven = DateTime(2026, 12, 22, 11);

  group('clashingTasks', () {
    test('less than 15 min apart on the same day, pending only', () {
      final all = [
        task('a', eleven),
        task('b', eleven.add(const Duration(minutes: 14))),
        task('c', eleven.add(const Duration(minutes: 15))), // exactly 15: fine
        task('d', eleven, done: true),
        task('e', eleven.add(const Duration(days: 1))),
      ];
      expect(clashingTasks(all, eleven).map((t) => t.id), ['a', 'b']);
    });

    test('editing: never itself nor its own repeat series', () {
      final me = task('a', eleven, title: 'Walk', repeat: 'daily');
      final all = [
        me,
        task('b', eleven, title: ' walk ', repeat: 'daily'),
        task('c', eleven, title: 'Walk'), // same title, not repeating: clashes
      ];
      expect(clashingTasks(all, eleven, editing: me).map((t) => t.id), ['c']);
    });

    test('same-minute chip rule', () {
      final a = task('a', eleven), b = task('b', eleven);
      final c = task('c', eleven.add(const Duration(minutes: 1)));
      expect(hasSameMinuteClash(a, [a, b, c]), isTrue);
      expect(hasSameMinuteClash(c, [a, b, c]), isFalse);
      expect(
        hasSameMinuteClash(a, [a, task('b', eleven, done: true)]),
        isFalse,
      );
    });
  });

  group('task form', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({'notifAsked': true});
      appState.resetForTest();
      taskFormNow = () => now;
    });
    tearDown(() {
      taskFormNow = DateTime.now;
      appLang.value = AppLang.en;
    });

    Future<void> openForm(WidgetTester tester, {Task? edit}) async {
      tester.view.physicalSize = const Size(412, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Scaffold(
            body: Builder(
              builder: (c) => Center(
                child: ElevatedButton(
                  onPressed: () => showTaskForm(c, task: edit),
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

    final warning = find.byKey(const ValueKey('clash-warning'));

    testWidgets('warns about another task at the time; +15 min clears it', (
      tester,
    ) async {
      appLang.value = AppLang.bn;
      appState.tasks.add(
        task('x', DateTime(2026, 12, 22, 11), title: '453ree'),
      );
      await openForm(tester);
      expect(warning, findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('clash-text'))).data,
        'এই সময়ে আরেকটা কাজ আছে: «453ree» (সকাল ১১:০০)',
      );
      await tester.tap(find.byKey(const ValueKey('clash-plus-15')));
      await pumpFor(tester, 400);
      expect(warning, findsNothing);
      expect(find.textContaining('সকাল ১১:১৫'), findsWidgets);
    });

    testWidgets('several clashes: "· 1 more"; +30 min moves the time', (
      tester,
    ) async {
      appState.tasks.addAll([
        task('x', DateTime(2026, 12, 22, 11), title: 'Call'),
        task('y', DateTime(2026, 12, 22, 11, 10), title: 'Mail'),
      ]);
      await openForm(tester);
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('clash-text'))).data,
        'Another task at this time: «Call» (11:00 AM) · 1 more',
      );
      await tester.tap(find.byKey(const ValueKey('clash-plus-30')));
      await pumpFor(tester, 400);
      expect(warning, findsNothing);
      expect(find.textContaining('11:30 AM'), findsWidgets);
    });

    testWidgets('no warning without a clash, nor about the task itself', (
      tester,
    ) async {
      final me = task('me', DateTime(2026, 12, 22, 11));
      appState.tasks.add(me);
      await openForm(tester, edit: me);
      expect(warning, findsNothing);
    });

    testWidgets('saving is still allowed', (tester) async {
      appState.tasks.add(task('x', DateTime(2026, 12, 22, 11)));
      await openForm(tester);
      await tester.enterText(find.byType(TextField).first, 'Walk');
      await pumpFor(tester, 600);
      final btn = find.text('Save task');
      await tester.ensureVisible(btn);
      await tester.tap(btn);
      await pumpFor(tester, 800);
      expect(appState.tasks.where((t) => t.title == 'Walk'), hasLength(1));
      expect(appState.tasks.firstWhere((t) => t.title == 'Walk').dueAt, eleven);
    });

    testWidgets('reminder preview lists before / at / after', (tester) async {
      appLang.value = AppLang.bn;
      await openForm(tester);
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('remind-preview'))).data,
        'সকাল ১১:০০-এ অ্যালার্ম',
      );
      await tester.tap(find.byKey(const ValueKey('remind-0')));
      await pumpFor(tester, 400);
      await tester.tap(find.text('১০ মিনিট আগে').last);
      await pumpFor(tester, 400);
      await tester.tap(find.byKey(const ValueKey('remind-after-0')));
      await pumpFor(tester, 400);
      await tester.tap(find.text('১০ মিনিট পরে').last);
      await pumpFor(tester, 400);
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('remind-preview'))).data,
        'সকাল ১০:৫০-এ আগাম নোটিফিকেশন · সকাল ১১:০০-এ অ্যালার্ম · সকাল ১১:১০-এ আবার মনে করাবে',
      );
      await tester.enterText(find.byType(TextField).first, 'Walk');
      await pumpFor(tester, 600);
      final btn = find.text('কাজ সেভ করুন');
      await tester.ensureVisible(btn);
      await tester.tap(btn);
      await pumpFor(tester, 800);
      final t = appState.tasks.single;
      expect((t.remindBefore, t.remindAfter), (10, 10));
    });
  });

  testWidgets('task card: "+10m" and the same-time chip', (tester) async {
    SharedPreferences.setMockInitialValues({'notifAsked': true});
    appState.resetForTest();
    final due = DateTime.now().add(const Duration(hours: 2));
    final a = task('a', due, after: 10), b = task('b', due, title: 'Other');
    appState.tasks.addAll([a, b]);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Scaffold(body: TaskCard(task: a, busy: false)),
      ),
    );
    await tester.pump();
    expect(find.byKey(const ValueKey('remind-after-a')), findsOneWidget);
    expect(find.text('+10m'), findsOneWidget);
    expect(find.byKey(const ValueKey('same-time-a')), findsOneWidget);
    expect(find.text('Same time'), findsOneWidget);
  });

  test('Task.remindAfter round-trips through JSON', () {
    final t = task('a', DateTime(2026, 12, 22, 11), after: 15);
    expect(Task.fromJson(t.toJson()).remindAfter, 15);
    expect(
      Task.fromJson({...t.toJson()}..remove('remindAfter')).remindAfter,
      0,
    );
  });
}

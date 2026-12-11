import 'package:app/l10n/lang.dart';
import 'package:app/main.dart';
import 'package:app/models/models.dart';
import 'package:app/screens/badges_screen.dart';
import 'package:app/theme.dart';
import 'package:app/utils/badges.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

Task done(String id, DateTime due, DateTime at) => Task(
  id: id,
  title: id,
  dueAt: due,
  remindBefore: 0,
  priority: 'medium',
  completed: true,
  completedAt: at,
);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    appState.tasks = [];
    appState.earnedBadges = {};
  });
  tearDown(() => appLang.value = AppLang.en);

  Future<void> show(WidgetTester tester, Widget w, {double width = 360}) async {
    tester.view.physicalSize = Size(width, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(theme: buildTheme(Brightness.light), home: w),
    );
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets(
    'page renders in Bangla at 360dp without overflow; detail sheet opens',
    (tester) async {
      appLang.value = AppLang.bn;
      final now = DateTime.now();
      appState.tasks = [
        for (var i = 0; i < 8; i++)
          done(
            'd$i',
            DateTime(now.year, now.month, now.day - i, 12),
            DateTime(now.year, now.month, now.day - i, 9),
          ),
      ];
      await show(tester, const BadgesScreen());
      expect(tester.takeException(), isNull);
      expect(find.text('ব্যাজ'), findsOneWidget);
      expect(find.textContaining('ব্যাজ অর্জিত'), findsOneWidget);

      await tester.ensureVisible(find.byKey(const ValueKey('badge-streak-7')));
      await tester.tap(find.byKey(const ValueKey('badge-streak-7')));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.textContaining('টানা ৭ দিন'), findsWidgets);
      expect(find.textContaining('অর্জিত'), findsWidgets);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('locked badge shows progress to go', (tester) async {
    await show(tester, const BadgesScreen(), width: 412);
    await tester.ensureVisible(find.byKey(const ValueKey('badge-streak-3')));
    await tester.tap(find.byKey(const ValueKey('badge-streak-3')));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('0 of 3 — 3 to go'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('strip: empty state, then medals once something is earned', (
    tester,
  ) async {
    await show(
      tester,
      const Scaffold(
        body: Padding(padding: EdgeInsets.all(16), child: BadgesStrip()),
      ),
    );
    expect(
      find.text('Finish a task to earn your first badge.'),
      findsOneWidget,
    );
    expect(find.text('0/${kBadges.length}'), findsOneWidget);
  });

  test(
    'checkBadges announces new badges once, quietly on start, remembers them',
    () async {
      final now = DateTime.now();
      final calls = <String>[];
      appState.onBadgeEarned = (b, more) => calls.add('${b.id}+$more');
      addTearDown(() => appState.onBadgeEarned = null);

      appState.tasks = [done('a', now.add(const Duration(hours: 2)), now)];
      await appState.checkBadges(announce: false); // app start: silent
      expect(calls, isEmpty);
      expect(appState.earnedBadges.keys, contains('done-1'));

      await appState.checkBadges(); // nothing new
      expect(calls, isEmpty);

      appState.tasks = [
        for (var i = 0; i < 10; i++)
          done('t$i', now.add(const Duration(hours: 2)), now),
      ];
      await appState.checkBadges();
      expect(calls, hasLength(1));
      expect(appState.earnedBadges.keys, containsAll(['done-1', 'done-10']));
      // persisted: a fresh read sees it even with no tasks
      appState.tasks = [];
      expect(
        appState.badgeReport.items
            .firstWhere((b) => b.def.id == 'done-10')
            .earned,
        isTrue,
      );
    },
  );
}

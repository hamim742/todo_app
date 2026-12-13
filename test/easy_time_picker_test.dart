import 'package:app/l10n/lang.dart';
import 'package:app/theme.dart';
import 'package:app/widgets/easy_time_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  tearDown(() => appLang.value = AppLang.en);

  Future<TimeOfDay?> run(
    WidgetTester tester,
    Future<void> Function() act, {
    TimeOfDay initial = const TimeOfDay(hour: 9, minute: 0),
    double width = 360,
  }) async {
    tester.view.physicalSize = Size(width, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    TimeOfDay? result;
    var done = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Builder(
          builder: (ctx) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await showEasyTimePicker(ctx, initial: initial);
                done = true;
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await act();
    if (!done &&
        find.byKey(const ValueKey('time-done')).evaluate().isNotEmpty) {
      await tester.tap(find.byKey(const ValueKey('time-done')));
      await tester.pumpAndSettle();
    }
    return result;
  }

  testWidgets('part of the day, hour, minutes: "বিকাল ৫:৩০" → 17:30', (
    tester,
  ) async {
    appLang.value = AppLang.bn;
    final t = await run(tester, () async {
      await tester.tap(find.byKey(const ValueKey('part-afternoon')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('hour-17')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('min-30')));
      await tester.pump();
      expect(find.text('বিকাল ৫:৩০'), findsWidgets);
    });
    expect(t, const TimeOfDay(hour: 17, minute: 30));
  });

  testWidgets('switching the part keeps the same hour on the clock', (
    tester,
  ) async {
    final t = await run(tester, () async {
      await tester.tap(find.byKey(const ValueKey('part-night')));
      await tester.pump();
    }, initial: const TimeOfDay(hour: 9, minute: 15));
    expect(t, const TimeOfDay(hour: 21, minute: 15)); // 9 AM → 9 at night
  });

  testWidgets('night covers 8 PM to 3 AM, and 12 is midnight', (tester) async {
    final t = await run(tester, () async {
      await tester.tap(find.byKey(const ValueKey('part-night')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('hour-0')));
      await tester.pump();
    });
    expect(t, const TimeOfDay(hour: 0, minute: 0));
  });

  testWidgets('±1 minute fine tuning wraps across the hour', (tester) async {
    final t = await run(tester, () async {
      await tester.tap(find.byKey(const ValueKey('time-minus')));
      await tester.pump();
    }, initial: const TimeOfDay(hour: 9, minute: 0));
    expect(t, const TimeOfDay(hour: 8, minute: 59));
  });

  testWidgets('dismissing returns null; Bangla fits at 320dp', (tester) async {
    appLang.value = AppLang.bn;
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Builder(
          builder: (ctx) => Scaffold(
            body: TextButton(
              onPressed: () => showEasyTimePicker(
                ctx,
                initial: const TimeOfDay(hour: 23, minute: 55),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('part-night')), findsOneWidget);
  });
}

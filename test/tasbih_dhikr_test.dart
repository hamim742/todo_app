// Tasbih per dhikr: each phrase has its own "today" and "last 7 days" count (also inside the 33·33·34 sequence),
// and one dhikr can have the user's own target (33 / 70 / 100 / 1000 / any number), kept per dhikr.
import 'dart:io';

import 'package:app/l10n/lang.dart';
import 'package:app/models/ibadat.dart';
import 'package:app/screens/tasbih_screen.dart';
import 'package:app/services/ibadat_store.dart';
import 'package:app/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

final content = IbadatContent.parse(File(kIbadatAsset).readAsStringSync());

Future<void> settle(WidgetTester t, [int ms = 600]) async {
  for (var i = 0; i < ms ~/ 100; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  late DateTime now;
  DateTime clock() => now;

  Future<IbadatStore> fresh() async {
    final s = IbadatStore(
      prefs: await SharedPreferences.getInstance(),
      clock: clock,
    );
    await s.ensureLoaded();
    return s;
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    now = DateTime(2026, 12, 21, 10);
  });

  group('store', () {
    test('counts each dhikr on its own, inside a sequence too', () async {
      final s = await fresh();
      final single = TasbihModes.dhikr('astaghfirullah');
      for (var i = 0; i < 5; i++) {
        s.tap(
          single,
          TasbihPlan.of(single, content),
          dhikrId: 'astaghfirullah',
        );
      }
      expect(s.dhikrToday('astaghfirullah'), 5);
      expect(s.dhikrToday('subhanallah'), 0);
      expect(s.todayTotal, 5);

      s.undo(single, dhikrId: 'astaghfirullah');
      expect(s.dhikrToday('astaghfirullah'), 4);
      expect(s.todayTotal, 4);
    });

    test('today rolls over at midnight; last 7 days keeps the week', () async {
      final s = await fresh();
      final mode = TasbihModes.dhikr('subhanallah');
      final plan = TasbihPlan.of(mode, content);
      now = DateTime(2026, 12, 21, 23, 59);
      for (var i = 0; i < 10; i++) {
        s.tap(mode, plan, dhikrId: 'subhanallah');
      }
      now = DateTime(2026, 12, 22, 0, 1);
      expect(s.dhikrToday('subhanallah'), 0);
      s.tap(mode, plan, dhikrId: 'subhanallah');
      expect(s.dhikrToday('subhanallah'), 1);
      expect(s.dhikrLastDays('subhanallah', 7), 11);
      // a week later the old day has dropped out of "last 7 days"
      now = DateTime(2026, 12, 28, 9);
      expect(s.dhikrLastDays('subhanallah', 7), 1);
      now = DateTime(2026, 12, 29, 9);
      expect(s.dhikrLastDays('subhanallah', 7), 0);
    });

    test('per-dhikr counts and targets survive a restart', () async {
      final s = await fresh();
      final mode = TasbihModes.dhikr('la-ilaha');
      await s.setTarget('la-ilaha', 1000, usual: 100);
      final plan = TasbihPlan.of(mode, content, targets: s.targets);
      expect(plan.steps, [1000]);
      for (var i = 0; i < 3; i++) {
        s.tap(mode, plan, dhikrId: 'la-ilaha');
      }
      await s.setMode(mode); // flushes the writes

      final again = await fresh();
      expect(again.dhikrToday('la-ilaha'), 3);
      expect(again.targets, {'la-ilaha': 1000});
      expect(again.targetFor(content.dhikrById('la-ilaha')!), 1000);
      // back to the usual count clears the override
      await again.setTarget('la-ilaha', 100, usual: 100);
      expect(again.targets, isEmpty);
    });

    test('the after-salah sequence keeps 33 · 33 · 34 whatever the targets', () {
      final plan = TasbihPlan.of(
        TasbihModes.afterSalah,
        content,
        targets: {'subhanallah': 100, 'allahu-akbar': 7},
      );
      expect(plan.steps, [33, 33, 34]);
      expect(
        TasbihPlan.of(
          TasbihModes.dhikr('subhanallah'),
          content,
          targets: {'subhanallah': 70},
        ).steps,
        [70],
      );
    });
  });

  group('screen', () {
    late IbadatStore store;
    setUp(() {
      store = IbadatStore(clock: clock);
      IbadatStore.instance = store;
      IbadatContent.setForTest(content);
    });
    tearDown(() {
      appLang.value = AppLang.en;
      IbadatStore.instance = IbadatStore();
    });

    Future<void> pump(WidgetTester t, String mode) async {
      t.view.physicalSize = const Size(412, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: TasbihScreen(mode: mode),
        ),
      );
      await settle(t);
    }

    String text(WidgetTester t, String key) =>
        t.widget<Text>(find.byKey(ValueKey(key))).data!;

    testWidgets('shows today and the week for the selected dhikr (Bangla)', (
      t,
    ) async {
      appLang.value = AppLang.bn;
      await pump(t, TasbihModes.dhikr('astaghfirullah'));
      for (var i = 0; i < 3; i++) {
        await t.tap(find.byKey(const ValueKey('tasbih-tap')));
        await t.pump(const Duration(milliseconds: 50));
      }
      expect(text(t, 'tasbih-dhikr-today'), 'আজ আস্তাগফিরুল্লাহ: ৩');
      expect(text(t, 'tasbih-dhikr-week'), '৭ দিনে: ৩');
      await t.tap(find.byKey(const ValueKey('tasbih-undo')));
      await t.pump();
      expect(text(t, 'tasbih-dhikr-today'), 'আজ আস্তাগফিরুল্লাহ: ২');
    });

    testWidgets('in the sequence each tap counts for the phrase being said', (
      t,
    ) async {
      await pump(t, TasbihModes.afterSalah);
      for (var i = 0; i < 34; i++) {
        await t.tap(find.byKey(const ValueKey('tasbih-tap')));
        await t.pump(const Duration(milliseconds: 20));
      }
      expect(store.dhikrToday('subhanallah'), 33);
      expect(store.dhikrToday('alhamdulillah'), 1);
      // the sequence has no target button
      expect(find.byKey(const ValueKey('tasbih-target-edit')), findsNothing);
      await t.tap(find.byKey(const ValueKey('tasbih-undo')));
      await t.pump();
      expect(store.dhikrToday('alhamdulillah'), 0);
      expect(store.dhikrToday('subhanallah'), 33);
      await settle(t, 3500);
    });

    testWidgets('a custom target is set from the sheet and used', (t) async {
      await pump(t, TasbihModes.dhikr('subhanallah'));
      expect(text(t, 'tasbih-target'), '/ 33');
      await t.tap(find.byKey(const ValueKey('tasbih-target-edit')));
      await settle(t);
      await t.tap(find.byKey(const ValueKey('tasbih-target-1000')));
      await settle(t);
      expect(text(t, 'tasbih-target'), '/ 1000');

      await t.tap(find.byKey(const ValueKey('tasbih-target-edit')));
      await settle(t);
      await t.enterText(
        find.byKey(const ValueKey('tasbih-target-custom')),
        '৫০',
      );
      await t.tap(find.byKey(const ValueKey('tasbih-target-save')));
      await settle(t);
      expect(text(t, 'tasbih-target'), '/ 50');
      expect(store.targets, {'subhanallah': 50});
      await settle(t, 3500);
    });
  });
}

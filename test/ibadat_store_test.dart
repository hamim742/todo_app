// IbadatStore: favourites and reading settings survive a restart; the tasbih counter counts, reaches its target,
// moves through 33 · 33 · 34, undoes, resets, and keeps today's total and a 30-day history across midnight.
import 'dart:convert';
import 'dart:io';

import 'package:app/models/ibadat.dart';
import 'package:app/services/ibadat_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final content = IbadatContent.parse(File(kIbadatAsset).readAsStringSync());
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

  test(
    'favourites are kept, in the order added, and survive a restart',
    () async {
      final s = await fresh();
      expect(s.favourites, isEmpty);
      expect(await s.toggleFavourite('sana'), isTrue);
      expect(await s.toggleFavourite('sleep'), isTrue);
      expect(s.isFavourite('sana'), isTrue);
      expect(s.favourites, ['sana', 'sleep']);
      expect(await s.toggleFavourite('sana'), isFalse);
      expect(s.favourites, ['sleep']);

      final again = await fresh();
      expect(again.favourites, ['sleep']);
      expect(again.isFavourite('sana'), isFalse);
    },
  );

  test(
    'reading settings persist and the Arabic size is kept in range',
    () async {
      final s = await fresh();
      expect(s.arabicSize, IbadatStore.kDefaultArabic);
      expect(s.showPron, isTrue);
      expect(s.showMeaning, isTrue);
      await s.setArabicSize(40);
      await s.setShowPron(false);
      await s.setShowMeaning(false);

      final again = await fresh();
      expect(again.arabicSize, 40);
      expect(again.showPron, isFalse);
      expect(again.showMeaning, isFalse);

      await again.setArabicSize(500);
      expect(again.arabicSize, IbadatStore.kMaxArabic);
      await again.setArabicSize(1);
      expect(again.arabicSize, IbadatStore.kMinArabic);
    },
  );

  test('a damaged saved value falls back to the defaults', () async {
    SharedPreferences.setMockInitialValues({
      IbadatStore.kReadingKey: '{not json',
      IbadatStore.kTasbihKey: '[1,2]',
    });
    final s = await fresh();
    expect(s.arabicSize, IbadatStore.kDefaultArabic);
    expect(s.todayTotal, 0);
    expect(s.mode, TasbihModes.afterSalah);
  });

  group('TasbihPlan', () {
    test('one dhikr of 33: counts up, full at 33, then a new round', () {
      const p = TasbihPlan([33]);
      expect(p.at(0).inStep, 0);
      expect(p.at(5).inStep, 5);
      expect(p.at(33).inStep, 33);
      expect(p.at(33).complete, isTrue);
      expect(p.at(33).rounds, 1);
      expect(p.at(34).inStep, 1);
      expect(p.at(34).complete, isFalse);
      expect(p.eventAt(32), TasbihEvent.counted);
      expect(p.eventAt(33), TasbihEvent.target);
      expect(p.eventAt(66), TasbihEvent.target);
    });

    test('33 · 33 · 34: the next phrase shows at 0 as soon as one is done', () {
      final p = TasbihPlan.of(TasbihModes.afterSalah, content);
      expect(p.steps, [33, 33, 34]);
      expect(p.round, 100);
      expect(p.at(32), (
        step: 0,
        inStep: 32,
        stepTarget: 33,
        rounds: 0,
        complete: false,
      ));
      expect(p.at(33).step, 1);
      expect(p.at(33).inStep, 0);
      expect(p.at(66).step, 2);
      expect(p.at(66).inStep, 0);
      expect(p.at(66).stepTarget, 34);
      expect(p.at(100), (
        step: 2,
        inStep: 34,
        stepTarget: 34,
        rounds: 1,
        complete: true,
      ));
      expect(p.at(101).step, 0);
      expect(p.at(101).inStep, 1);
      expect(p.eventAt(33), TasbihEvent.step);
      expect(p.eventAt(66), TasbihEvent.step);
      expect(p.eventAt(100), TasbihEvent.done);
      expect(p.eventAt(50), TasbihEvent.counted);
    });

    test('free count has no target; an unknown mode counts freely', () {
      final p = TasbihPlan.of(TasbihModes.free, content);
      expect(p.isFree, isTrue);
      expect(p.at(250).inStep, 250);
      expect(p.at(250).stepTarget, isNull);
      expect(p.eventAt(100), TasbihEvent.counted);
      expect(TasbihPlan.of('dhikr:nope', content).isFree, isTrue);
      expect(
        TasbihPlan.of(TasbihModes.dhikr('astaghfirullah'), content).steps,
        [100],
      );
    });
  });

  test('tapping counts per dhikr, reports the target, and persists', () async {
    final s = await fresh();
    final mode = TasbihModes.dhikr('subhanallah');
    final plan = TasbihPlan.of(mode, content);
    final events = [for (var i = 0; i < 33; i++) s.tap(mode, plan)];
    expect(events.last, TasbihEvent.target);
    expect(events.where((e) => e == TasbihEvent.target), hasLength(1));
    expect(s.count(mode), 33);
    expect(s.count(TasbihModes.free), 0);
    s.tap(TasbihModes.free, TasbihPlan.freeCount);
    expect(s.todayTotal, 34);
    expect(s.lifetime, 34);
    await s.setMode(mode); // flushes the last write too

    final again = await fresh();
    expect(again.count(mode), 33);
    expect(again.count(TasbihModes.free), 1);
    expect(again.todayTotal, 34);
    expect(again.lifetime, 34);
    expect(again.mode, mode);
  });

  test(
    'the after-salah sequence moves on by itself and finishes at 100',
    () async {
      final s = await fresh();
      const mode = TasbihModes.afterSalah;
      final plan = TasbihPlan.of(mode, content);
      final events = [for (var i = 0; i < 100; i++) s.tap(mode, plan)];
      expect(events[32], TasbihEvent.step);
      expect(events[65], TasbihEvent.step);
      expect(events[99], TasbihEvent.done);
      expect(events.where((e) => e != TasbihEvent.counted), hasLength(3));
      expect(plan.at(s.count(mode)).complete, isTrue);
    },
  );

  test(
    'undo takes one back (also off the totals); reset zeroes only the count',
    () async {
      final s = await fresh();
      final mode = TasbihModes.dhikr('astaghfirullah');
      final plan = TasbihPlan.of(mode, content);
      for (var i = 0; i < 5; i++) {
        s.tap(mode, plan);
      }
      expect(s.undo(mode), isTrue);
      expect(s.count(mode), 4);
      expect(s.todayTotal, 4);
      expect(s.lifetime, 4);
      await s.reset(mode);
      expect(s.count(mode), 0);
      expect(s.undo(mode), isFalse); // nothing to undo
      expect(s.todayTotal, 4);
      expect(s.lifetime, 4);
    },
  );

  test('today\'s total starts again after midnight; the history keeps the last 30 days', () async {
    final s = await fresh();
    const mode = TasbihModes.free;
    now = DateTime(2026, 12, 21, 23, 59);
    for (var i = 0; i < 7; i++) {
      s.tap(mode, TasbihPlan.freeCount);
    }
    expect(s.todayTotal, 7);
    now = DateTime(2026, 12, 22, 0, 1); // past midnight
    expect(s.todayTotal, 0);
    s.tap(mode, TasbihPlan.freeCount);
    s.tap(mode, TasbihPlan.freeCount);
    expect(s.todayTotal, 2);
    expect(s.count(mode), 9); // the counter itself carries on
    expect(s.lifetime, 9);
    final week = s.lastDays(7);
    expect(week, hasLength(7));
    expect(week.last.day, DateTime(2026, 12, 22));
    expect(week.last.count, 2);
    expect(week[5].count, 7);
    expect(week.first.count, 0);

    // 40 days later: the old days are gone, the lifetime total stays
    now = DateTime(2027, 1, 31, 9);
    s.tap(mode, TasbihPlan.freeCount);
    expect(s.history.keys, ['2027-01-31']);
    expect(s.lifetime, 10);
    await s.setHaptics(false);

    final again = await fresh();
    expect(again.history, {'2027-01-31': 1});
    expect(again.haptics, isFalse);
    final saved = jsonDecode(
      (await SharedPreferences.getInstance()).getString(
        IbadatStore.kTasbihKey,
      )!,
    ) as Map;
    expect(
      (saved['history'] as Map).length,
      lessThanOrEqualTo(IbadatStore.kHistoryDays),
    );
  });

  test('the history never holds more than 30 days', () async {
    final s = await fresh();
    for (var d = 0; d < 45; d++) {
      now = DateTime(2026, 11, 1 + d, 12);
      s.tap(TasbihModes.free, TasbihPlan.freeCount);
    }
    expect(s.history, hasLength(IbadatStore.kHistoryDays));
    expect(s.lifetime, 45);
  });
}

// The Ibadat texts parse from the real assets/ibadat/ibadat.json: counts, links, the rak'ah table, search and the
// dua of the day.
import 'dart:io';

import 'package:app/l10n/lang.dart';
import 'package:app/models/ibadat.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final c = IbadatContent.parse(File(kIbadatAsset).readAsStringSync());
  tearDown(() => appLang.value = AppLang.en);

  test('every list has the expected number of entries', () {
    expect(c.itemsOf(IbadatCategory.kalima), hasLength(6));
    expect(c.itemsOf(IbadatCategory.salahDua), hasLength(17));
    expect(c.itemsOf(IbadatCategory.surah), hasLength(6));
    expect(c.itemsOf(IbadatCategory.daily), hasLength(11));
    expect(c.dhikr, hasLength(8));
    expect(c.rules, hasLength(6));
    expect(c.rakats, hasLength(6));
    expect(c.sequences, hasLength(1));
    expect(c.allItems, hasLength(40));
    expect(c.noteBn, contains('হানাফি'));
    expect(c.noteEn, contains('Hanafi'));
  });

  test('every item has a title, Arabic, pronunciation and meaning in both languages; ids are unique', () {
    final ids = <String>{};
    for (final i in c.allItems) {
      expect(ids.add(i.id), isTrue, reason: 'duplicate id ${i.id}');
      for (final s in [
        i.titleBn,
        i.titleEn,
        i.arabic,
        i.pronBn,
        i.pronEn,
        i.meaningBn,
        i.meaningEn,
      ]) {
        expect(s.trim(), isNotEmpty, reason: i.id);
      }
      expect(i.arabic, matches(RegExp(r'[\u0600-\u06FF]')), reason: i.id);
    }
    for (final d in c.dhikr) {
      expect(d.arabic, isNotEmpty);
      expect(d.target, greaterThan(0));
    }
  });

  test('optional fields: when, ref and repeat', () {
    final ruku = c.item('ruku')!;
    expect(ruku.repeat, 3);
    expect(ruku.whenBn, isNotNull);
    expect(c.item('surah-fatiha')!.ref, 'সূরা ১');
    expect(c.item('kalima-tayyiba')!.when, isNull);
    expect(c.item('kalima-tayyiba')!.repeat, isNull);
  });

  test('every rule link opens an item', () {
    expect(c.brokenLinks(), isEmpty);
    final links = [
      for (final r in c.rules)
        for (final l in [...r.steps, ...r.notes]) ...l.links,
    ];
    expect(links, isNotEmpty);
    expect(c.rules.firstWhere((r) => r.id == 'witr').notes.first.links, [
      'rabbana-atina',
    ]);
  });

  test('the after-salah sequence is 33 · 33 · 34 of existing dhikr', () {
    final s = c.sequence('after-salah')!;
    expect(s.steps, ['subhanallah', 'alhamdulillah', 'allahu-akbar']);
    expect([for (final id in s.steps) c.dhikrById(id)!.target], [33, 33, 34]);
  });

  test('rak\'ah table totals (Hanafi)', () {
    final totals = {for (final w in c.rakats) w.id: w.total};
    expect(totals, {
      'fajr': 4,
      'dhuhr': 12,
      'asr': 8,
      'maghrib': 7,
      'isha': 17,
      'jumuah': 14,
    });
    final fard = {for (final w in c.rakats) w.id: w.fard};
    expect(fard['fajr'], 2);
    expect(fard['maghrib'], 3);
    expect(fard['jumuah'], 2);
    for (final w in c.rakats) {
      for (final p in w.parts) {
        expect(c.rakatKinds.containsKey(p.kind), isTrue, reason: p.kind);
      }
    }
    appLang.value = AppLang.bn;
    expect(c.kindName('fard'), 'ফরজ');
    appLang.value = AppLang.en;
    expect(c.kindName('witr'), 'Witr (wājib)');
  });

  group('search', () {
    test('by Bangla title', () {
      final hits = c.search('ঘুমানোর');
      expect(hits.first.id, 'sleep');
      expect(c.search('সানা').first.id, 'sana');
    });
    test('by English, with or without the diacritics', () {
      expect(c.search('Subhanaka').map((i) => i.id), contains('sana'));
      expect(c.search('Subḥānaka').map((i) => i.id), contains('sana'));
      expect(c.search('Ayat al-Kursi').map((i) => i.id), isNotEmpty);
    });
    test('by meaning, and nothing for nonsense', () {
      expect(
        c.search('Messenger of Allah').map((i) => i.id),
        contains('kalima-tayyiba'),
      );
      expect(c.search('zzzqqq'), isEmpty);
      expect(c.search('   '), isEmpty);
    });
    test('folding drops Latin and Arabic marks', () {
      expect(foldForSearch('Subḥānallāh'), 'subhanallah');
      expect(foldForSearch('سُبْحَانَ'), 'سبحان');
    });
  });

  test(
    'the dua of the day is stable within a day and changes the next day',
    () {
      final a = c.duaOfTheDay(DateTime(2026, 12, 21, 0, 5))!;
      final b = c.duaOfTheDay(DateTime(2026, 12, 21, 23, 55))!;
      final next = c.duaOfTheDay(DateTime(2026, 12, 22, 8))!;
      expect(a.id, b.id);
      expect(next.id, isNot(a.id));
      expect(c.duaPool, hasLength(28));
      expect(c.duaPool, contains(a));
    },
  );

  test('pronunciation preview is the first sentence; share text has all three parts', () {
    final f = c.item('surah-fatiha')!;
    expect(f.pronPreview, 'Bismillāhir-raḥmānir-raḥīm');
    final t = f.shareText();
    expect(t, contains(f.arabic));
    expect(t, contains(f.pronEn));
    expect(t, contains(f.meaningEn));
  });
}

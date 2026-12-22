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
    expect(c.itemsOf(IbadatCategory.daily), hasLength(27));
    expect(c.itemsOf(IbadatCategory.morning), hasLength(6));
    expect(c.names99.names, hasLength(99));
    expect(c.dhikr, hasLength(8));
    expect(c.rules, hasLength(6));
    expect(c.rakats, hasLength(6));
    expect(c.sequences, hasLength(1));
    expect(c.allItems, hasLength(62));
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

  test('ids are unique across every section, and every item link resolves', () {
    final seen = <String, IbadatCategory>{};
    for (final cat in IbadatCategory.values) {
      for (final i in c.itemsOf(cat)) {
        expect(
          seen.containsKey(i.id),
          isFalse,
          reason: '${i.id} is in ${seen[i.id]?.name} and ${cat.name}',
        );
        seen[i.id] = cat;
        expect(i.category, cat);
        for (final l in i.links) {
          expect(
            c.item(l) != null || c.dhikrById(l) != null,
            isTrue,
            reason: '${i.id} → $l',
          );
        }
      }
    }
    expect(c.item('three-quls')!.links, [
      'surah-ikhlas',
      'surah-falaq',
      'surah-nas',
    ]);
    expect(
      c.dhikrById(c.item('subhanallahi-wabihamdihi-100')!.links.single),
      isNotNull,
    );
    expect(c.item('journey')!.links, ['travel']);
  });

  test('optional source link and grade note', () {
    final s = c.item('sayyidul-istighfar')!;
    expect(s.category, IbadatCategory.morning);
    expect(s.sourceUrl, 'https://sunnah.com/bukhari:6306');
    // a plain "Bukhari." note was dropped (the ref already says it); real notes come in both languages
    expect(s.gradeNote, isNull);
    final iftar = c.item('iftar')!;
    expect(iftar.gradeNote, isNotEmpty);
    expect(iftar.gradeNoteEn, isNotEmpty);
    for (final i in c.allItems) {
      if (i.sourceUrl != null) {
        expect(Uri.parse(i.sourceUrl!).scheme, 'https', reason: i.id);
      }
    }
    expect(c.allItems.where((i) => i.sourceUrl != null), isNotEmpty);
    // older items without them still parse
    final k = c.item('kalima-tayyiba')!;
    expect(k.sourceUrl, isNull);
    expect(k.gradeNote, isNull);
    expect(k.links, isEmpty);
  });

  test('the 99 names: numbered 1…99, every field in both languages, notes', () {
    final names = c.names99.names;
    expect([for (final x in names) x.n], [for (var i = 1; i <= 99; i++) i]);
    for (final x in names) {
      for (final s in [x.arabic, x.bn, x.en, x.meaningBn, x.meaningEn]) {
        expect(s.trim(), isNotEmpty, reason: '${x.n}');
      }
      expect(x.arabic, matches(RegExp(r'[\u0600-\u06FF]')), reason: '${x.n}');
    }
    expect({for (final x in names) x.arabic}, hasLength(99));
    expect(c.names99.gradingNoteBn, isNotEmpty);
    expect(c.names99.gradingNoteEn, isNotEmpty);
    expect(c.names99.editionNote, isNotEmpty);
    expect(c.names99.sourceUrl, startsWith('https://'));
    expect(names[1].en, 'Ar-Raḥmān');
  });

  test('a JSON without the new sections still parses', () {
    final old = IbadatContent.parse('{"kalimas": [], "daily_duas": []}');
    expect(old.names99.names, isEmpty);
    expect(old.itemsOf(IbadatCategory.morning), isEmpty);
    expect(old.searchNames('rahman'), isEmpty);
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
    test('morning & evening adhkar and the 99 names', () {
      for (final q in ['sayyid', 'সাইয়্যিদুল', 'sayyidul istighfar']) {
        expect(
          c.search(q).map((i) => i.id),
          contains('sayyidul-istighfar'),
          reason: q,
        );
      }
      List<int> nums(String q) => [for (final x in c.searchNames(q)) x.n];
      expect(nums('রাহমান'), contains(2));
      expect(nums('rahman'), contains(2));
      expect(nums('Ar-Raḥmān'), contains(2));
      expect(nums('৯৯'), [99]);
      expect(nums('99'), [99]);
      expect(nums('৫'), [5]);
      expect(nums('100'), isEmpty);
      expect(nums('Merciful'), contains(3));
      expect(nums('sayyid'), isEmpty);
      expect(nums('zzzz'), isEmpty);
      expect(nums('  '), isEmpty);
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
      expect(c.duaPool, hasLength(44));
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

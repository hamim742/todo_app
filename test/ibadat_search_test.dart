// Ibadat search: Banglish / Bangla / English spellings of the same thing find it ("kalema", "oju", "durud",
// "কুরসী"), long and short Bangla vowels count as one, and the rule sections (অজু, বিতর, সাহু…) are results too.
import 'dart:io';

import 'package:app/l10n/lang.dart';
import 'package:app/models/ibadat.dart';
import 'package:app/screens/ibadat_reading.dart';
import 'package:app/services/ibadat_store.dart';
import 'package:app/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

final content = IbadatContent.parse(File(kIbadatAsset).readAsStringSync());

Future<void> settle(WidgetTester t, [int ms = 800]) async {
  for (var i = 0; i < ms ~/ 100; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  List<String> ids(String q) => [for (final i in content.search(q)) i.id];
  List<String> rules(String q) => [
    for (final r in content.searchRules(q)) r.id,
  ];

  group('items', () {
    final cases = <String, String>{
      'kalema': 'kalima-tayyiba',
      'kalima': 'kalima-shahadat',
      'কলেমা': 'kalima-tamjid',
      'কালিমা': 'kalima-tawhid',
      'durud': 'durood',
      'darood': 'durood',
      'দুরুদ': 'durood',
      'দরূদ': 'durood',
      'ayatul kursi': 'ayatul-kursi',
      'kursi': 'ayatul-kursi',
      'কুরসী': 'ayatul-kursi',
      'ghum': 'sleep',
      'ঘুম': 'sleep',
      'khawa': 'eat-start',
      'eat': 'eat-end',
      'fateha': 'surah-fatiha',
      'ফাতেহা': 'surah-fatiha',
      'সুরা ফাতিহা': 'surah-fatiha', // সূরা typed with a short u
    };
    cases.forEach((q, id) {
      test('"$q" finds $id', () => expect(ids(q), contains(id)));
    });

    test('a title match still comes first', () {
      expect(ids('kalema').first, startsWith('kalima-'));
      expect(ids('কুরসী').first, 'ayatul-kursi');
    });

    test('nonsense still finds nothing', () {
      expect(ids('কিছুইনেই'), isEmpty);
      expect(rules('কিছুইনেই'), isEmpty);
    });
  });

  group('rule sections', () {
    final cases = <String, String>{
      'oju': 'wudu',
      'ozu': 'wudu',
      'wuzu': 'wudu',
      'অযু': 'wudu',
      'ওজু': 'wudu',
      'অজু': 'wudu',
      'নামাজের নিয়ম': 'how-to-pray',
      'namaz': 'how-to-pray',
      'বিতর': 'witr',
      'vitr': 'witr',
      'সিজদায়ে সাহু': 'sahu',
      'sahw': 'sahu',
      'নিষিদ্ধ সময়': 'forbidden',
    };
    cases.forEach((q, id) {
      test('"$q" finds the rule $id', () => expect(rules(q), contains(id)));
    });
  });

  group('screen', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      IbadatStore.instance = IbadatStore(clock: () => DateTime(2026, 12, 21));
      IbadatContent.setForTest(content);
    });
    tearDown(() {
      appLang.value = AppLang.en;
      IbadatStore.instance = IbadatStore();
    });

    testWidgets('a rule result opens the rules screen at that section', (
      t,
    ) async {
      appLang.value = AppLang.bn;
      t.view.physicalSize = const Size(412, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.light),
          home: const IbadatSearchScreen(),
        ),
      );
      await settle(t);
      await t.enterText(
        find.byKey(const ValueKey('ibadat-search-field')),
        'নিষিদ্ধ সময়',
      );
      await settle(t, 300);
      expect(
        find.byKey(const ValueKey('ibadat-rule-hit-forbidden')),
        findsOneWidget,
      );
      await t.tap(find.byKey(const ValueKey('ibadat-rule-hit-forbidden')));
      await settle(t, 1200);
      final body = find.byKey(const ValueKey('rule-body-forbidden'));
      expect(body, findsOneWidget);
      // scrolled into view
      final r = t.getRect(find.byKey(const ValueKey('rule-forbidden')));
      expect(r.top, greaterThanOrEqualTo(0));
      expect(r.top, lessThan(900));
      expect(t.takeException(), isNull);
    });
  });
}

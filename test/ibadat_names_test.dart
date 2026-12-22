// The two newer Ibadat sections: morning & evening adhkar (a list like the other dua lists) and the 99 names of
// Allah (grid, search by number / name / meaning, a sheet with the whole name), their place in the global search,
// the tappable source link with its grade note, the "see also" links, and Bangla at 320 / 360dp.
import 'dart:io';

import 'package:app/l10n/lang.dart';
import 'package:app/models/ibadat.dart';
import 'package:app/screens/ibadat_names_screen.dart';
import 'package:app/screens/ibadat_reading.dart';
import 'package:app/screens/ibadat_screen.dart';
import 'package:app/screens/tasbih_screen.dart';
import 'package:app/services/app_links.dart';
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
  late IbadatStore store;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    store = IbadatStore(clock: () => DateTime(2026, 12, 21, 10));
    IbadatStore.instance = store;
    IbadatContent.setForTest(content);
  });
  tearDown(() {
    appLang.value = AppLang.en;
    IbadatStore.instance = IbadatStore();
    openExternalForTest = null;
  });

  Future<void> pumpScreen(
    WidgetTester t,
    Widget home, {
    Size size = const Size(412, 900),
  }) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        key: UniqueKey(),
        theme: buildTheme(Brightness.light),
        home: home,
      ),
    );
    await settle(t, 500);
  }

  Finder down() => find
      .byWidgetPredicate(
        (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
      )
      .last;

  Future<void> tapKey(WidgetTester t, String key) async {
    final f = find.byKey(ValueKey(key));
    if (f.evaluate().isEmpty) {
      await t.scrollUntilVisible(f, 200, scrollable: down());
    }
    await t.ensureVisible(f);
    await t.pump();
    await t.tap(f);
    await settle(t);
  }

  group('hub tiles', () {
    testWidgets('morning & evening: list → detail, favourite shows up', (
      t,
    ) async {
      await pumpScreen(t, const IbadatScreen());
      expect(find.text('Morning & evening'), findsOneWidget);
      expect(find.text('6 adhkar'), findsOneWidget);
      await tapKey(t, 'ibadat-tile-morning-evening');
      for (final i in content.itemsOf(IbadatCategory.morning)) {
        await t.scrollUntilVisible(
          find.byKey(ValueKey('ibadat-item-${i.id}')),
          200,
          scrollable: down(),
        );
      }
      await tapKey(t, 'fav-amsayna');
      expect(store.isFavourite('amsayna'), isTrue);
      await tapKey(t, 'ibadat-item-amsayna');
      expect(
        find.byKey(const ValueKey('detail-title-amsayna')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('islamic-title-morningEvening')),
        findsOneWidget,
      );
      expect(t.takeException(), isNull);
      // the favourites list has it too
      await pumpScreen(t, const IbadatListScreen());
      expect(find.byKey(const ValueKey('ibadat-item-amsayna')), findsOneWidget);
    });

    testWidgets('99 names: grid with notes, numbers in Bangla', (t) async {
      appLang.value = AppLang.bn;
      await pumpScreen(t, const IbadatScreen());
      expect(find.text('আল্লাহর ৯৯ নাম'), findsOneWidget);
      await tapKey(t, 'ibadat-tile-names99');
      expect(find.byType(IbadatNamesScreen), findsOneWidget);
      expect(
        find.text(content.names99.gradingNoteBn),
        findsOneWidget,
        reason: 'grading note in Bangla',
      );
      expect(find.text(content.names99.editionNoteText), findsOneWidget);
      expect(find.byKey(const ValueKey('name99-1')), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('name99-2')),
          matching: find.text('২'),
        ),
        findsOneWidget,
      );
      expect(find.text('আর-রাহমান'), findsOneWidget);
      await t.scrollUntilVisible(
        find.byKey(const ValueKey('name99-99')),
        400,
        scrollable: down(),
      );
      expect(find.text('৯৯'), findsWidgets);
      expect(t.takeException(), isNull);
    });
  });

  group('99 names screen', () {
    testWidgets('search by Bangla, Banglish, number; tap → sheet', (t) async {
      await pumpScreen(t, const IbadatNamesScreen());
      final field = find.byKey(const ValueKey('names99-search'));

      Future<void> search(String q) async {
        await t.enterText(field, q);
        await settle(t, 300);
      }

      await search('রাহমান');
      expect(find.byKey(const ValueKey('name99-2')), findsOneWidget);
      expect(find.byKey(const ValueKey('name99-1')), findsNothing);

      await search('rahman');
      expect(find.byKey(const ValueKey('name99-2')), findsOneWidget);

      await search('৯৯');
      expect(find.byKey(const ValueKey('name99-99')), findsOneWidget);
      expect(find.byKey(const ValueKey('name99-9')), findsNothing);

      await search('zzzz');
      expect(find.byKey(const ValueKey('names99-empty')), findsOneWidget);

      await tapKey(t, 'names99-search-clear');
      expect(find.byKey(const ValueKey('name99-1')), findsOneWidget);

      await search('Patient');
      await tapKey(t, 'name99-99');
      expect(find.byKey(const ValueKey('name99-sheet-99')), findsOneWidget);
      final x = content.names99.names[98];
      expect(find.text(x.en), findsWidgets);
      expect(find.text(x.meaningEn), findsWidgets);
      expect(find.text(x.meaningBn), findsOneWidget);
      expect(find.text('Name 99 of 99'), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('the source opens outside the app', (t) async {
      final opened = <Uri>[];
      openExternalForTest = (u) async {
        opened.add(u);
        return true;
      };
      await pumpScreen(t, const IbadatNamesScreen());
      await tapKey(t, 'names99-source');
      expect(opened, [Uri.parse(content.names99.sourceUrl!)]);
    });
  });

  group('global search', () {
    for (final (q, key) in [
      ('রাহমান', 'ibadat-name-hit-2'),
      ('rahman', 'ibadat-name-hit-2'),
      ('৯৯', 'ibadat-name-hit-99'),
      ('sayyid', 'ibadat-item-sayyidul-istighfar'),
      ('সাইয়্যিদুল', 'ibadat-item-sayyidul-istighfar'),
    ]) {
      testWidgets('"$q" finds $key', (t) async {
        await pumpScreen(t, const IbadatSearchScreen());
        await t.enterText(find.byKey(const ValueKey('ibadat-search-field')), q);
        await settle(t, 300);
        await t.scrollUntilVisible(
          find.byKey(ValueKey(key)),
          300,
          scrollable: down(),
        );
        expect(find.byKey(ValueKey(key)), findsOneWidget);
        expect(t.takeException(), isNull);
      });
    }

    testWidgets('a name hit opens its sheet', (t) async {
      await pumpScreen(t, const IbadatSearchScreen());
      await t.enterText(
        find.byKey(const ValueKey('ibadat-search-field')),
        '৯৯',
      );
      await settle(t, 300);
      await tapKey(t, 'ibadat-name-hit-99');
      expect(find.byKey(const ValueKey('name99-sheet-99')), findsOneWidget);
    });
  });

  group('detail page', () {
    Future<void> openItem(WidgetTester t, String id, {Size? size}) async {
      final it = content.item(id)!;
      final list = content.itemsOf(it.category);
      await pumpScreen(
        t,
        IbadatDetailScreen(items: list, initialIndex: list.indexOf(it)),
        size: size ?? const Size(412, 900),
      );
    }

    testWidgets('a ref with source_url is a link; the grade note is under it', (
      t,
    ) async {
      final opened = <Uri>[];
      openExternalForTest = (u) async {
        opened.add(u);
        return true;
      };
      // iftar has both a source link and a reader-facing grading note
      await openItem(t, 'iftar');
      final it = content.item('iftar')!;
      await tapKey(t, 'detail-ref-link-iftar');
      expect(opened, [Uri.parse(it.sourceUrl!)]);
      expect(find.byKey(const ValueKey('detail-grade-iftar')), findsOneWidget);
      expect(find.text(it.gradeNoteText!), findsOneWidget);
    });

    testWidgets('a ref without source_url stays plain text', (t) async {
      final it = content.allItems.firstWhere(
        (i) => i.ref != null && i.sourceUrl == null,
      );
      await openItem(t, it.id);
      await t.scrollUntilVisible(
        find.byKey(ValueKey('detail-ref-${it.id}')),
        200,
        scrollable: down(),
      );
      expect(find.byKey(ValueKey('detail-ref-link-${it.id}')), findsNothing);
      expect(find.byKey(ValueKey('detail-grade-${it.id}')), findsNothing);
    });

    testWidgets(
      'see also: the three Quls open their surahs; a dhikr the counter',
      (t) async {
        await openItem(t, 'three-quls');
        await tapKey(t, 'detail-link-three-quls-surah-ikhlas');
        expect(
          find.byKey(const ValueKey('detail-title-surah-ikhlas')),
          findsOneWidget,
        );
        await openItem(t, 'subhanallahi-wabihamdihi-100');
        await tapKey(
          t,
          'detail-link-subhanallahi-wabihamdihi-100-subhanallahi-wabihamdihi',
        );
        expect(find.byType(TasbihScreen), findsOneWidget);
        expect(t.takeException(), isNull);
      },
    );

    for (final w in [320.0, 360.0]) {
      testWidgets('Bangla at ${w.toInt()}dp: new screens fit', (t) async {
        appLang.value = AppLang.bn;
        final size = Size(w, 640);
        await pumpScreen(t, const IbadatScreen(), size: size);
        await t.scrollUntilVisible(
          find.byKey(const ValueKey('ibadat-tile-names99')),
          200,
          scrollable: down(),
        );
        expect(t.takeException(), isNull, reason: 'hub');

        await pumpScreen(
          t,
          const IbadatListScreen(category: IbadatCategory.morning),
          size: size,
        );
        expect(t.takeException(), isNull, reason: 'morning list');
        for (final i in content.itemsOf(IbadatCategory.morning)) {
          await openItem(t, i.id, size: size);
          await t.dragUntilVisible(
            find.byKey(ValueKey('detail-share-${i.id}')),
            find.byKey(ValueKey('ibadat-page-${i.id}')),
            const Offset(0, -300),
          );
          expect(t.takeException(), isNull, reason: 'detail ${i.id}');
        }

        await pumpScreen(t, const IbadatNamesScreen(), size: size);
        // every card, top to bottom
        await t.scrollUntilVisible(
          find.byKey(const ValueKey('name99-99')),
          300,
          scrollable: down(),
        );
        expect(t.takeException(), isNull, reason: 'names grid');
        // the last card can sit at the very bottom edge: bring it fully into view before tapping
        await t.ensureVisible(find.byKey(const ValueKey('name99-99')));
        await settle(t);
        await t.tap(find.byKey(const ValueKey('name99-99')));
        await settle(t);
        expect(find.byKey(const ValueKey('name99-sheet-99')), findsOneWidget);
        expect(t.takeException(), isNull, reason: 'name sheet');

        await pumpScreen(t, const IbadatSearchScreen(), size: size);
        await t.enterText(
          find.byKey(const ValueKey('ibadat-search-field')),
          'রাহমান',
        );
        await settle(t, 300);
        expect(t.takeException(), isNull, reason: 'search');
      });
    }
  });
}

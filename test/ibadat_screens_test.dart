// The Ibadat screens: the hub's tiles and cards, list → swipeable detail, search, favourites, reading settings,
// rules with links, the tasbih counter, the always-there tab, and Bangla at 320 / 360dp.
import 'dart:async';
import 'dart:io';

import 'package:app/l10n/lang.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:app/main.dart';
import 'package:app/models/ibadat.dart';
import 'package:app/screens/ibadat_names_screen.dart';
import 'package:app/screens/ibadat_reading.dart';
import 'package:app/screens/ibadat_rules_screen.dart';
import 'package:app/screens/ibadat_screen.dart';
import 'package:app/screens/prayer_times_screen.dart';
import 'package:app/screens/qibla_screen.dart';
import 'package:app/screens/tasbih_screen.dart';
import 'package:app/services/app_links.dart';
import 'package:app/services/heading_source.dart';
import 'package:app/services/ibadat_store.dart';
import 'package:app/theme.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_backend.dart';

class _FakeHeading implements HeadingSource {
  final _c = StreamController<double?>.broadcast();
  @override
  bool get available => true;
  @override
  Stream<double?> get headings => _c.stream;
}

final content = IbadatContent.parse(File(kIbadatAsset).readAsStringSync());

Future<void> settle(WidgetTester t, [int ms = 1000]) async {
  for (var i = 0; i < ms ~/ 100; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

String textOf(WidgetTester t, String key) =>
    t.widget<Text>(find.byKey(ValueKey(key))).data!;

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
    shareText = shareTextMessage;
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

  /// Scrolls the (vertical) list until [key] is built and on screen.
  Future<void> reveal(WidgetTester t, String key) async {
    final f = find.byKey(ValueKey(key));
    if (f.evaluate().isEmpty) {
      await t.scrollUntilVisible(
        f,
        200,
        scrollable: find
            .byWidgetPredicate(
              (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
            )
            .last,
      );
    }
    await t.ensureVisible(f);
    await t.pump();
  }

  Future<void> tapKey(WidgetTester t, String key) async {
    final f = find.byKey(ValueKey(key));
    if (f.evaluate().isEmpty) {
      // further down a lazy list: scroll it into being first
      await t.scrollUntilVisible(
        f,
        200,
        scrollable: find
            .byWidgetPredicate(
              (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
            )
            .last,
      );
    }
    await t.ensureVisible(f);
    await t.pump();
    await t.tap(f);
    await settle(t, 800);
  }

  Future<void> back(WidgetTester t) async {
    await t.binding.handlePopRoute();
    await settle(t, 800);
  }

  group('hub', () {
    testWidgets('every tile opens its screen', (t) async {
      final fake = _FakeHeading();
      headingSourceFactory = () => fake;
      addTearDown(() => headingSourceFactory = DeviceHeadingSource.new);
      await pumpScreen(t, const IbadatScreen());
      final expected = <String, Finder>{
        'kalima': find.byKey(const ValueKey('ibadat-item-kalima-tayyiba')),
        'salah-duas': find.byKey(const ValueKey('ibadat-item-sana')),
        'surahs': find.byKey(const ValueKey('ibadat-item-surah-fatiha')),
        'daily-duas': find.byKey(const ValueKey('ibadat-item-sleep')),
        'morning-evening': find.byKey(
          const ValueKey('ibadat-item-sayyidul-istighfar'),
        ),
        'names99': find.byKey(const ValueKey('names99-list')),
        'rules': find.byType(IbadatRulesScreen),
        'tasbih': find.byType(TasbihScreen),
        'qibla': find.byType(QiblaScreen),
        'favourites': find.text('No favourites yet'),
      };
      for (final e in expected.entries) {
        await tapKey(t, 'ibadat-tile-${e.key}');
        expect(e.value, findsOneWidget, reason: e.key);
        expect(t.takeException(), isNull, reason: e.key);
        await back(t);
        expect(find.byKey(const ValueKey('ibadat-hub')), findsOneWidget);
      }
      expect(find.byKey(const ValueKey('ibadat-note')), findsOneWidget);
      expect(textOf(t, 'ibadat-note'), content.noteEn);
    });

    testWidgets(
      'the prayer card shows the next prayer and opens Prayer times',
      (t) async {
        SharedPreferences.setMockInitialValues({});
        await appState.loadSettings();
        await pumpScreen(t, const IbadatScreen());
        // AppState.clock is pinned to 1 Sep 2026, 10:00 (a Tuesday) by flutter_test_config
        expect(textOf(t, 'ibadat-next-prayer'), startsWith('Dhuhr · '));
        expect(textOf(t, 'ibadat-next-countdown'), startsWith('in '));
        expect(textOf(t, 'ibadat-district'), 'Dhaka');
        await tapKey(t, 'ibadat-prayer-card');
        expect(find.byType(PrayerTimesScreen), findsOneWidget);
        expect(find.byKey(const ValueKey('next-prayer')), findsOneWidget);
        expect(find.byKey(const ValueKey('prayer-toggle')), findsNothing);
        await t.dragUntilVisible(
          find.byKey(const ValueKey('prayer-toggle')),
          find.byType(Scrollable).last,
          const Offset(0, -300),
        );
        expect(find.byKey(const ValueKey('prayer-toggle')), findsOneWidget);
      },
    );

    testWidgets(
      'the prayer card wraps instead of cutting the time (320dp, font 1.3)',
      (t) async {
        appLang.value = AppLang.bn;
        t.view.physicalSize = const Size(320, 900);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        await t.pumpWidget(
          MaterialApp(
            key: UniqueKey(),
            theme: buildTheme(Brightness.light),
            builder: (c, child) => MediaQuery(
              data: MediaQuery.of(c)
                  .copyWith(textScaler: const TextScaler.linear(1.3)),
              child: child!,
            ),
            home: const IbadatScreen(),
          ),
        );
        await settle(t, 500);
        expect(t.takeException(), isNull);
        for (final key in ['ibadat-next-prayer', 'ibadat-next-countdown']) {
          final p = t.renderObject<RenderParagraph>(
            find.descendant(
              of: find.byKey(ValueKey(key)),
              matching: find.byType(RichText),
            ),
          );
          expect(
            p.didExceedMaxLines,
            isFalse,
            reason: '$key ${textOf(t, key)} ${p.size}',
          );
          expect(textOf(t, key), isNot(contains('…')), reason: key);
        }
      },
    );

    testWidgets('the dua of the day opens its page', (t) async {
      await pumpScreen(t, const IbadatScreen());
      final d = content.duaOfTheDay(DateTime(2026, 9, 1, 10))!;
      expect(textOf(t, 'ibadat-dua-of-day-title'), d.titleEn);
      await tapKey(t, 'ibadat-dua-of-day');
      expect(find.byKey(ValueKey('detail-title-${d.id}')), findsOneWidget);
    });

    testWidgets('the tasbih tile shows today\'s count', (t) async {
      await store.ensureLoaded();
      final plan = TasbihPlan.of(TasbihModes.afterSalah, content);
      for (var i = 0; i < 12; i++) {
        store.tap(TasbihModes.afterSalah, plan);
      }
      await pumpScreen(t, const IbadatScreen());
      expect(find.text('Today 12'), findsOneWidget);
    });
  });

  testWidgets('search finds a dua by its Bangla title and opens it', (t) async {
    appLang.value = AppLang.bn;
    await pumpScreen(t, const IbadatScreen());
    await tapKey(t, 'ibadat-search');
    await t.enterText(
      find.byKey(const ValueKey('ibadat-search-field')),
      'ঘুমানোর',
    );
    await settle(t, 300);
    expect(find.byKey(const ValueKey('ibadat-item-sleep')), findsOneWidget);
    await tapKey(t, 'ibadat-item-sleep');
    expect(find.byKey(const ValueKey('detail-title-sleep')), findsOneWidget);
    expect(find.text('ঘুমানোর আগে'), findsWidgets);

    await back(t);
    await t.enterText(
      find.byKey(const ValueKey('ibadat-search-field')),
      'কিছুইনেই',
    );
    await settle(t, 300);
    expect(find.text('কিছু পাওয়া যায়নি'), findsOneWidget);
  });

  testWidgets('detail: swipe and arrows move through the same list', (t) async {
    final list = content.itemsOf(IbadatCategory.salahDua);
    await pumpScreen(t, IbadatDetailScreen(items: list));
    expect(textOf(t, 'detail-position'), '1 / 17');
    expect(
      find.byKey(const ValueKey('detail-title-takbir-tahrima')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('detail-when-takbir-tahrima')),
      findsOneWidget,
    );

    await t.drag(
      find.byKey(const ValueKey('ibadat-pager')),
      const Offset(-300, 0),
    );
    await settle(t);
    expect(textOf(t, 'detail-position'), '2 / 17');
    expect(find.byKey(const ValueKey('detail-title-sana')), findsOneWidget);

    await tapKey(t, 'detail-next');
    expect(textOf(t, 'detail-position'), '3 / 17');
    await tapKey(t, 'detail-prev');
    await tapKey(t, 'detail-prev');
    expect(textOf(t, 'detail-position'), '1 / 17');
    expect(
      t.widget<IconButton>(find.byKey(const ValueKey('detail-prev'))).onPressed,
      isNull,
    );

    // repeat chip and source on rukūʿ
    final ruku = list.indexWhere((i) => i.id == 'ruku');
    await pumpScreen(t, IbadatDetailScreen(items: list, initialIndex: ruku));
    expect(find.byKey(const ValueKey('detail-repeat-ruku')), findsOneWidget);
    expect(find.text('Say 3 times (at least)'), findsOneWidget);
  });

  testWidgets('reading settings change the page and are remembered', (t) async {
    final list = content.itemsOf(IbadatCategory.kalima);
    await pumpScreen(t, IbadatDetailScreen(items: list));
    double arabicSize() => t
        .widget<Text>(
          find.descendant(
            of: find.byKey(const ValueKey('detail-arabic-kalima-tayyiba')),
            matching: find.byType(Text),
          ),
        )
        .style!
        .fontSize!;
    expect(arabicSize(), IbadatStore.kDefaultArabic);
    expect(
      find.byKey(const ValueKey('detail-pron-kalima-tayyiba')),
      findsOneWidget,
    );

    await tapKey(t, 'reading-settings');
    await t.drag(
      find.byKey(const ValueKey('arabic-size-slider')),
      const Offset(300, 0),
    );
    await settle(t, 300);
    await t.tap(find.byKey(const ValueKey('toggle-pron')));
    await settle(t, 300);
    await t.tap(find.byKey(const ValueKey('toggle-meaning')));
    await settle(t, 300);
    await back(t); // close the sheet

    expect(arabicSize(), greaterThan(IbadatStore.kDefaultArabic));
    expect(
      find.byKey(const ValueKey('detail-pron-kalima-tayyiba')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('detail-meaning-kalima-tayyiba')),
      findsNothing,
    );

    final again = IbadatStore();
    await again.ensureLoaded();
    expect(again.showPron, isFalse);
    expect(again.showMeaning, isFalse);
    expect(again.arabicSize, store.arabicSize);
  });

  testWidgets('copy and share send the Arabic, pronunciation and meaning', (
    t,
  ) async {
    String? copied, shared;
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    addTearDown(
      () => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    shareText = (s) async {
      shared = s;
      return true;
    };
    final item = content.item('sana')!;
    await pumpScreen(t, IbadatDetailScreen(items: [item]));
    await tapKey(t, 'detail-copy-sana');
    await tapKey(t, 'detail-share-sana');
    for (final s in [copied, shared]) {
      expect(s, contains(item.arabic));
      expect(s, contains(item.pronEn));
      expect(s, contains(item.meaningEn));
    }
  });

  testWidgets(
    'favourites: star in the list and on the page, listed under Favourites',
    (t) async {
      await pumpScreen(
        t,
        const IbadatListScreen(category: IbadatCategory.kalima),
      );
      await tapKey(t, 'fav-kalima-tawhid');
      expect(store.isFavourite('kalima-tawhid'), isTrue);
      await tapKey(t, 'ibadat-item-kalima-tayyiba');
      await tapKey(t, 'detail-fav');
      expect(store.isFavourite('kalima-tayyiba'), isTrue);
      await back(t);

      await pumpScreen(t, const IbadatListScreen());
      expect(
        find.byKey(const ValueKey('ibadat-item-kalima-tawhid')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('ibadat-item-kalima-tayyiba')),
        findsOneWidget,
      );
      await tapKey(t, 'fav-kalima-tawhid'); // un-star: it leaves the list
      expect(
        find.byKey(const ValueKey('ibadat-item-kalima-tawhid')),
        findsNothing,
      );

      final again = IbadatStore();
      await again.ensureLoaded();
      expect(again.favourites, ['kalima-tayyiba']);
    },
  );

  testWidgets('rules: rak\'ah table, numbered steps, links open the dua', (
    t,
  ) async {
    await pumpScreen(t, const IbadatRulesScreen());
    expect(textOf(t, 'rakat-total-fajr'), '4 rak’ahs');
    await reveal(t, 'rakat-isha');
    expect(textOf(t, 'rakat-total-isha'), '17 rak’ahs');
    await reveal(t, 'rakat-footnote');
    expect(textOf(t, 'rakat-footnote'), contains('Hanafi'));

    expect(find.byKey(const ValueKey('rule-body-how-to-pray')), findsNothing);
    await tapKey(t, 'rule-how-to-pray');
    expect(find.byKey(const ValueKey('rule-body-how-to-pray')), findsOneWidget);
    await tapKey(t, 'rule-link-how-to-pray-2-sana');
    expect(find.byKey(const ValueKey('detail-title-sana')), findsOneWidget);
    expect(textOf(t, 'detail-position'), '2 / 17');
    await back(t);

    // a link in a note
    await tapKey(t, 'rule-witr');
    await tapKey(t, 'rule-note-link-witr-0-rabbana-atina');
    expect(
      find.byKey(const ValueKey('detail-title-rabbana-atina')),
      findsOneWidget,
    );
  });

  group('tasbih', () {
    Future<void> chooseMode(WidgetTester t, String mode) async {
      final f = find.byKey(ValueKey('tasbih-mode-${tasbihModeKey(mode)}'));
      await t.dragUntilVisible(
        f,
        find.byKey(const ValueKey('tasbih-modes')),
        const Offset(-150, 0),
      );
      await t.pump();
      await t.tap(f);
      await settle(t, 500);
    }

    Future<void> tapCounter(WidgetTester t, int times) async {
      for (var i = 0; i < times; i++) {
        await t.tap(find.byKey(const ValueKey('tasbih-tap')));
        await t.pump(const Duration(milliseconds: 20));
      }
      await t.pump(const Duration(milliseconds: 300));
    }

    testWidgets(
      'one dhikr: counts, says when the target is reached, undo and reset',
      (t) async {
        final haptics = <String>[];
        t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method == 'HapticFeedback.vibrate') {
              haptics.add('${call.arguments}');
            }
            return null;
          },
        );
        addTearDown(
          () => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            null,
          ),
        );
        await pumpScreen(t, const TasbihScreen());
        await chooseMode(t, TasbihModes.dhikr('subhanallah'));
        expect(textOf(t, 'tasbih-target'), '/ 33');
        expect(textOf(t, 'tasbih-pron'), 'Subḥānallāh');

        await tapCounter(t, 32);
        expect(textOf(t, 'tasbih-count'), '32');
        expect(find.byKey(const ValueKey('tasbih-message')), findsNothing);
        await tapCounter(t, 1);
        expect(textOf(t, 'tasbih-count'), '33');
        expect(textOf(t, 'tasbih-message'), contains('done'));
        expect(haptics.where((h) => h.contains('heavy')), hasLength(1));
        expect(haptics.where((h) => h.contains('selection')), hasLength(32));

        await tapCounter(t, 1); // a new round
        expect(textOf(t, 'tasbih-count'), '1');
        expect(textOf(t, 'tasbih-rounds'), '1 round done');
        expect(textOf(t, 'tasbih-today'), '34');

        await tapKey(t, 'tasbih-undo');
        expect(textOf(t, 'tasbih-count'), '33');
        expect(textOf(t, 'tasbih-today'), '33');

        // vibration off: no more haptics
        await tapKey(t, 'tasbih-haptic');
        haptics.clear();
        await tapCounter(t, 2);
        expect(haptics, isEmpty);

        await tapKey(t, 'tasbih-reset');
        await t.tap(find.text('Reset').last);
        await settle(t, 600);
        expect(textOf(t, 'tasbih-count'), '0');
        expect(textOf(t, 'tasbih-today'), '35'); // what was said stays counted
        expect(t.takeException(), isNull);
      },
    );

    testWidgets('after salah: 33 → 33 → 34 with a message at each step', (
      t,
    ) async {
      await pumpScreen(t, const TasbihScreen());
      await chooseMode(t, TasbihModes.afterSalah);
      expect(textOf(t, 'tasbih-step'), 'Step 1 of 3');
      await tapCounter(t, 33);
      expect(textOf(t, 'tasbih-step'), 'Step 2 of 3');
      expect(textOf(t, 'tasbih-pron'), 'Al-ḥamdu lillāh');
      expect(textOf(t, 'tasbih-count'), '0');
      expect(textOf(t, 'tasbih-message'), contains('now Al-ḥamdu lillāh'));
      await tapCounter(t, 33);
      expect(textOf(t, 'tasbih-step'), 'Step 3 of 3');
      expect(textOf(t, 'tasbih-target'), '/ 34');
      await tapCounter(t, 34);
      expect(textOf(t, 'tasbih-count'), '34');
      expect(textOf(t, 'tasbih-message'), contains('complete'));
      await settle(t, 3500); // the message fades
      expect(find.byKey(const ValueKey('tasbih-message')), findsNothing);
      expect(textOf(t, 'tasbih-today'), '100');
    });

    testWidgets('free count has no target; the choice is remembered', (
      t,
    ) async {
      await pumpScreen(t, const TasbihScreen());
      await chooseMode(t, TasbihModes.free);
      await tapCounter(t, 150);
      expect(textOf(t, 'tasbih-count'), '150');
      expect(textOf(t, 'tasbih-target'), 'free count');
      expect(find.byKey(const ValueKey('tasbih-message')), findsNothing);

      final again = IbadatStore();
      await again.ensureLoaded();
      expect(again.mode, TasbihModes.free);
      expect(again.count(TasbihModes.free), 150);
    });

    testWidgets('Bangla digits and the 7-day row', (t) async {
      appLang.value = AppLang.bn;
      await pumpScreen(t, const TasbihScreen());
      await tapCounter(t, 12);
      expect(textOf(t, 'tasbih-count'), '১২');
      expect(textOf(t, 'tasbih-today'), '১২');
      expect(textOf(t, 'tasbih-target'), '/ ৩৩');
      expect(find.byKey(const ValueKey('tasbih-week')), findsOneWidget);
      final today = t.getSize(find.byKey(const ValueKey('tasbih-day-6')));
      final before = t.getSize(find.byKey(const ValueKey('tasbih-day-5')));
      expect(today.height, greaterThan(before.height));
    });
  });

  group('the Ibadat tab', () {
    testWidgets('is there even with prayer reminders off, and opens the hub', (
      t,
    ) async {
      t.view.physicalSize = const Size(412, 1000);
      t.view.devicePixelRatio = 1;
      addTearDown(() {
        appState.stopTicker();
        t.view.reset();
      });
      SharedPreferences.setMockInitialValues({'notifAsked': true});
      await appState.loadSettings();
      await appState.setPrayerTimesEnabled(false);
      addTearDown(() => appState.setPrayerTimesEnabled(true));
      final server = FakeServer();
      await http.runWithClient(() async {
        await t.pumpWidget(const TodoApp());
        appState.start();
        await settle(t, 2500);
        expect(appState.prayerTimesEnabled, isFalse);
        expect(find.byKey(const ValueKey('tab-ibadat')), findsOneWidget);
        await t.tap(find.byKey(const ValueKey('tab-ibadat')));
        await settle(t, 1000);
        expect(find.byKey(const ValueKey('ibadat-hub')), findsOneWidget);
        expect(
          find.byKey(const ValueKey('ibadat-tile-tasbih')),
          findsOneWidget,
        );
        await t.tap(find.byKey(const ValueKey('ibadat-prayer-card')));
        await settle(t, 1200);
        expect(find.byType(PrayerTimesScreen), findsOneWidget);
        expect(t.takeException(), isNull);
      }, () => server.client());
    });
  });

  group('Bangla, narrow phones', () {
    for (final w in [320.0, 360.0]) {
      testWidgets(
        '${w.toInt()}dp: hub, lists, detail, search, rules and tasbih fit',
        (t) async {
          appLang.value = AppLang.bn;
          final size = Size(w, 640);
          await pumpScreen(t, const IbadatScreen(), size: size);
          expect(find.text('কালেমা'), findsOneWidget);
          await t.dragUntilVisible(
            find.byKey(const ValueKey('ibadat-note')),
            find.byKey(const ValueKey('ibadat-hub')),
            const Offset(0, -300),
          );
          expect(t.takeException(), isNull, reason: 'hub');

          for (final c in IbadatCategory.values) {
            await pumpScreen(t, IbadatListScreen(category: c), size: size);
            expect(t.takeException(), isNull, reason: 'list ${c.name}');
          }
          for (final id in [
            'kalima-radde-kufr',
            'ayatul-kursi',
            'surah-fatiha',
            'ruku',
            'travel',
          ]) {
            final it = content.item(id)!;
            final list = content.itemsOf(it.category);
            await pumpScreen(
              t,
              IbadatDetailScreen(items: list, initialIndex: list.indexOf(it)),
              size: size,
            );
            await t.dragUntilVisible(
              find.byKey(ValueKey('detail-share-$id')),
              find.byKey(ValueKey('ibadat-page-$id')),
              const Offset(0, -300),
            );
            expect(t.takeException(), isNull, reason: 'detail $id');
          }
          await tapKey(t, 'reading-settings');
          expect(t.takeException(), isNull, reason: 'reading settings');

          await pumpScreen(t, const IbadatNamesScreen(), size: size);
          await t.dragUntilVisible(
            find.byKey(const ValueKey('name99-12')),
            find.byKey(const ValueKey('names99-list')),
            const Offset(0, -300),
          );
          expect(t.takeException(), isNull, reason: '99 names');

          await pumpScreen(t, const IbadatSearchScreen(), size: size);
          await t.enterText(
            find.byKey(const ValueKey('ibadat-search-field')),
            'দোয়া',
          );
          await settle(t, 300);
          expect(t.takeException(), isNull, reason: 'search');

          await pumpScreen(t, const IbadatRulesScreen(), size: size);
          for (final r in content.rules) {
            await tapKey(t, 'rule-${r.id}');
          }
          await t.dragUntilVisible(
            find.byKey(const ValueKey('rule-body-forbidden')),
            find.byKey(const ValueKey('rules-list')),
            const Offset(0, -300),
          );
          expect(t.takeException(), isNull, reason: 'rules');

          for (final m in [
            TasbihModes.afterSalah,
            TasbihModes.dhikr('la-hawla'),
            TasbihModes.free,
          ]) {
            await pumpScreen(t, TasbihScreen(mode: m), size: size);
            await t.tap(find.byKey(const ValueKey('tasbih-tap')));
            await settle(t, 300);
            expect(textOf(t, 'tasbih-count'), '১');
            expect(t.takeException(), isNull, reason: 'tasbih $m');
          }
          // a small phone too
          await pumpScreen(t, const TasbihScreen(), size: Size(w, 568));
          expect(t.takeException(), isNull, reason: 'tasbih short');
        },
      );
    }
  });
}

// The Ibadat review gate: meta.reviewed_by / meta.reviewed_on in ibadat.json decide the line under the hub and
// under every dua — "awaiting a scholar's review" until both are set, then who checked it and when.
import 'dart:convert';
import 'dart:io';

import 'package:app/l10n/lang.dart';
import 'package:app/models/ibadat.dart';
import 'package:app/screens/ibadat_reading.dart';
import 'package:app/screens/ibadat_screen.dart';
import 'package:app/services/ibadat_store.dart';
import 'package:app/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _raw = File(kIbadatAsset).readAsStringSync();

/// The real content with the sign-off fields replaced.
IbadatContent withReview(Object? by, Object? on) {
  final j = jsonDecode(_raw) as Map<String, dynamic>;
  (j['meta'] as Map<String, dynamic>)
    ..['reviewed_by'] = by
    ..['reviewed_on'] = on;
  return IbadatContent.parse(jsonEncode(j));
}

const pendingEn =
    'This section is awaiting review by a scholar — please check with a scholar if unsure.';
const pendingBn =
    'এই অংশের আরবি ও অর্থ এখনো আলেমের যাচাইয়ের অপেক্ষায় — সন্দেহ হলে কোনো আলেমের কাছে মিলিয়ে নিন।';

Future<void> settle(WidgetTester t, [int ms = 600]) async {
  for (var i = 0; i < ms ~/ 100; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  tearDown(() {
    appLang.value = AppLang.en;
    IbadatStore.instance = IbadatStore();
  });

  group('content', () {
    test('the shipped files carry both fields, still null (not reviewed)', () {
      for (final path in [
        kIbadatAsset,
        '../frontend/src/content/ibadat.json',
      ]) {
        final meta =
            (jsonDecode(File(path).readAsStringSync()) as Map)['meta'] as Map;
        expect(meta.containsKey('reviewed_by'), isTrue, reason: path);
        expect(meta.containsKey('reviewed_on'), isTrue, reason: path);
        expect(meta['reviewed_by'], isNull, reason: path);
        expect(meta['reviewed_on'], isNull, reason: path);
      }
      final c = IbadatContent.parse(_raw);
      expect(c.reviewed, isFalse);
      expect(ibadatReviewText(c), pendingEn);
    });

    test('pending text in Bangla', () {
      appLang.value = AppLang.bn;
      expect(ibadatReviewText(withReview(null, null)), pendingBn);
    });

    test('blank or half-filled sign-off still counts as pending', () {
      expect(withReview('  ', '2027-01-15').reviewed, isFalse);
      expect(withReview('Mufti Abdullah', null).reviewed, isFalse);
      expect(withReview(null, '2027-01-15').reviewed, isFalse);
    });

    test('signed off: name and date', () {
      final c = withReview('Mufti Abdullah', '2027-01-15');
      expect(c.reviewed, isTrue);
      expect(ibadatReviewText(c), 'Reviewed by Mufti Abdullah, Jan 15, 2027');
      appLang.value = AppLang.bn;
      expect(
        ibadatReviewText(c),
        'যাচাই করেছেন: Mufti Abdullah, ১৫ জানুয়ারি ২০২৭',
      );
    });

    test('a date that is not ISO is shown as written', () {
      expect(
        ibadatReviewText(withReview('Mufti Abdullah', 'Rajab 1448')),
        'Reviewed by Mufti Abdullah, Rajab 1448',
      );
    });
  });

  group('screens', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      IbadatStore.instance = IbadatStore(clock: () => DateTime(2026, 12, 21));
    });

    Future<void> pump(WidgetTester t, Widget home) async {
      t.view.physicalSize = const Size(412, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          theme: buildTheme(Brightness.light),
          home: home,
        ),
      );
      await settle(t);
    }

    final note = find.byKey(const ValueKey('ibadat-review-note'));

    testWidgets('hub footer: pending', (t) async {
      IbadatContent.setForTest(withReview(null, null));
      await pump(t, const IbadatScreen());
      await t.dragUntilVisible(
        note,
        find.byKey(const ValueKey('ibadat-hub')),
        const Offset(0, -300),
      );
      expect(t.widget<Text>(note).data, pendingEn);
    });

    testWidgets('dua page: signed off', (t) async {
      final c = withReview('Mufti Abdullah', '2027-01-15');
      IbadatContent.setForTest(c);
      final items = c.itemsOf(IbadatCategory.values.first);
      await pump(t, IbadatDetailScreen(items: items));
      await t.dragUntilVisible(
        note,
        find.byKey(ValueKey('ibadat-page-${items.first.id}')),
        const Offset(0, -300),
      );
      expect(
        t.widget<Text>(note).data,
        'Reviewed by Mufti Abdullah, Jan 15, 2027',
      );
    });

    testWidgets('dua page: pending, in Bangla', (t) async {
      appLang.value = AppLang.bn;
      final c = withReview(null, null);
      IbadatContent.setForTest(c);
      final items = c.itemsOf(IbadatCategory.values.first);
      await pump(t, IbadatDetailScreen(items: items));
      await t.dragUntilVisible(
        note,
        find.byKey(ValueKey('ibadat-page-${items.first.id}')),
        const Offset(0, -300),
      );
      expect(t.widget<Text>(note).data, pendingBn);
    });
  });
}

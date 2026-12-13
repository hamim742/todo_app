import 'dart:async';

import 'package:app/l10n/lang.dart';
import 'package:app/screens/prayer_times_screen.dart';
import 'package:app/screens/qibla_screen.dart';
import 'package:app/services/heading_source.dart';
import 'package:app/main.dart' show appState;
import 'package:app/utils/prayer_times.dart';
import 'package:app/utils/qibla.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakeHeading implements HeadingSource {
  FakeHeading({this.available = true});
  @override
  final bool available;
  final _c = StreamController<double?>.broadcast();
  void emit(double? v) => _c.add(v);
  @override
  Stream<double?> get headings => _c.stream;
}

final dhaka = districtById('dhaka');
final q = qiblaBearing(dhaka.lat, dhaka.lng);

Future<void> pump(WidgetTester t, HeadingSource s, {Size? size}) async {
  if (size != null) {
    t.view.physicalSize = size * 3;
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
  }
  await t.pumpWidget(
    MaterialApp(
      home: QiblaScreen(key: UniqueKey(), source: s, district: dhaka),
    ),
  );
}

String dialLabel(WidgetTester t) =>
    t.getSemantics(find.byKey(const ValueKey('qibla-dial'))).label;

String text(WidgetTester t, String key) =>
    (t.widget(find.byKey(ValueKey(key))) as Text).data!;

void main() {
  tearDown(() => appLang.value = AppLang.en);
  late SemanticsHandle sem;
  setUp(() => sem = SemanticsBinding.instance.ensureSemantics());
  tearDown(() => sem.dispose());

  testWidgets('dial follows the heading', (t) async {
    final s = FakeHeading();
    await pump(t, s);
    s.emit(90);
    await t.pump(const Duration(milliseconds: 50));
    expect(dialLabel(t), contains('90.0°'));
    s.emit(null); // ignored
    await t.pump(const Duration(milliseconds: 50));
    expect(dialLabel(t), contains('90.0°'));
    expect(text(t, 'qibla-status'), contains('Turn left'));
  });

  testWidgets('wrap-around: 359 then 1 moves 2 degrees, not 358', (t) async {
    final s = FakeHeading();
    await pump(t, s);
    s.emit(359);
    await t.pump(const Duration(milliseconds: 50));
    s.emit(1);
    await t.pump(const Duration(milliseconds: 50));
    final label = dialLabel(t);
    final deg = double.parse(RegExp(r'([\d.]+)°').firstMatch(label)!.group(1)!);
    expect(deg > 359 || deg < 1, isTrue, reason: label);
  });

  testWidgets('aligned at +-2 degrees, not at +-10', (t) async {
    for (final off in [2.0, -2.0]) {
      final s = FakeHeading();
      await pump(t, s);
      s.emit(q + off);
      await t.pump(const Duration(milliseconds: 50));
      expect(text(t, 'qibla-status'), 'You are facing the Qibla ✓');
    }
    for (final off in [10.0, -10.0]) {
      final s = FakeHeading();
      await pump(t, s);
      s.emit(q + off);
      await t.pump(const Duration(milliseconds: 50));
      expect(text(t, 'qibla-status'), isNot(contains('facing')));
      expect(text(t, 'qibla-status'), contains(off > 0 ? 'left' : 'right'));
    }
  });

  testWidgets('fallback without a sensor', (t) async {
    await pump(t, FakeHeading(available: false));
    expect(text(t, 'qibla-status'), contains('No compass sensor'));
    expect(text(t, 'qibla-status'), contains('277.6°'));
    expect(dialLabel(t), contains('fixed'));
  });

  testWidgets('Bangla text and digits', (t) async {
    appLang.value = AppLang.bn;
    final s = FakeHeading();
    await pump(t, s);
    expect(text(t, 'qibla-degrees'), 'কিবলা ২৭৭.৬° · উত্তর থেকে পশ্চিম দিকে');
    expect(text(t, 'qibla-distance'), contains('ঢাকা থেকে মক্কা: ৫,১৭২ কিমি'));
    expect(
      find.textContaining('ফোন ৮-এর মতো ঘুরিয়ে ক্যালিব্রেট করুন'),
      findsOneWidget,
    );
    s.emit(q);
    await t.pump(const Duration(milliseconds: 50));
    expect(text(t, 'qibla-status'), 'আপনি কিবলার দিকে আছেন ✓');
    expect(find.textContaining(RegExp(r'[0-9]')), findsNothing);
  });

  for (final w in [320.0, 360.0]) {
    testWidgets('no overflow at ${w}dp in Bangla', (t) async {
      appLang.value = AppLang.bn;
      await pump(t, FakeHeading(), size: Size(w, 640));
      expect(t.takeException(), isNull);
      await pump(t, FakeHeading(available: false), size: Size(w, 640));
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('opens from the Prayer screen', (t) async {
    SharedPreferences.setMockInitialValues({});
    final fake = FakeHeading();
    headingSourceFactory = () => fake;
    addTearDown(() => headingSourceFactory = DeviceHeadingSource.new);
    await t.pumpWidget(const MaterialApp(home: PrayerTimesScreen()));
    await t.pump(const Duration(milliseconds: 50));
    final entry = find.byKey(const ValueKey('open-qibla'));
    await t.ensureVisible(entry);
    await t.tap(entry);
    await t.pumpAndSettle();
    expect(find.byType(QiblaScreen), findsOneWidget);
    expect(appState.ramadanDistrict.id, isNotEmpty);
  });
}

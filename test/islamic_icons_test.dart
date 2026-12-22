// The Ibadat glyphs: every one parses and paints at icon sizes, the hub tiles show them, and the path data is the
// same as the web's (frontend/src/components/ibadat/IslamicIcons.tsx) when that file is next to the app.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:app/models/ibadat.dart';
import 'package:app/screens/ibadat_screen.dart';
import 'package:app/services/ibadat_store.dart';
import 'package:app/theme.dart';
import 'package:app/widgets/islamic_icons.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('every path parses and stays inside the 24-unit box', () {
    for (final g in IslamicGlyph.values) {
      final paths = islamicGlyphPathData(g);
      expect(paths, isNotEmpty, reason: g.name);
      for (final d in paths) {
        final b = parseSvgPath(d).getBounds();
        expect(b.isEmpty && b.width == 0 && b.height == 0, isFalse, reason: d);
        expect(b.left, greaterThanOrEqualTo(0), reason: '${g.name}: $d');
        expect(b.top, greaterThanOrEqualTo(0), reason: '${g.name}: $d');
        expect(b.right, lessThanOrEqualTo(24), reason: '${g.name}: $d');
        expect(b.bottom, lessThanOrEqualTo(24), reason: '${g.name}: $d');
      }
    }
  });

  test('a malformed path is refused, not looped on', () {
    expect(() => parseSvgPath('M1 1L2 2Z 3 3'), throwsFormatException);
  });

  testWidgets('every glyph paints at 24 and 48 px, sized like an Icon', (
    t,
  ) async {
    final shot = GlobalKey();
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Scaffold(
          body: Center(
            child: RepaintBoundary(
              key: shot,
              child: ColoredBox(
                color: Colors.white,
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final size in [24.0, 48.0])
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (final g in IslamicGlyph.values)
                              Padding(
                                padding: const EdgeInsets.all(4),
                                child: IslamicIcon(
                                  g,
                                  key: ValueKey('${g.name}-$size'),
                                  size: size,
                                  color: AppColors.today(Brightness.light),
                                ),
                              ),
                          ],
                        ),
                      // no size: follows the IconTheme, as Icon does
                      const IconTheme(
                        data: IconThemeData(size: 32),
                        child: IslamicIcon(
                          IslamicGlyph.kalima,
                          key: ValueKey('themed'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    expect(t.takeException(), isNull);
    for (final g in IslamicGlyph.values) {
      for (final size in [24.0, 48.0]) {
        expect(
          t.getSize(find.byKey(ValueKey('${g.name}-$size'))),
          Size(size, size),
        );
      }
    }
    expect(t.getSize(find.byKey(const ValueKey('themed'))), const Size(32, 32));

    // ICON_SHOT=/path/to.png flutter test test/islamic_icons_test.dart saves a picture to look at
    final out = Platform.environment['ICON_SHOT'];
    if (out != null && out.isNotEmpty) {
      await t.runAsync(() async {
        final rb =
            shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final img = await rb.toImage(pixelRatio: 3);
        final png = await img.toByteData(format: ui.ImageByteFormat.png);
        File(out).writeAsBytesSync(png!.buffer.asUint8List());
      });
    }
  });

  testWidgets('the hub tiles show their glyphs', (t) async {
    SharedPreferences.setMockInitialValues({});
    IbadatStore.instance = IbadatStore(clock: () => DateTime(2026, 12, 21, 10));
    IbadatContent.setForTest(
      IbadatContent.parse(File(kIbadatAsset).readAsStringSync()),
    );
    addTearDown(() => IbadatStore.instance = IbadatStore());
    t.view.physicalSize = const Size(412, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: const IbadatScreen(),
      ),
    );
    for (var i = 0; i < 5; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    const tiles = {
      'kalima': IslamicGlyph.kalima,
      'salah-duas': IslamicGlyph.salahDua,
      'surahs': IslamicGlyph.surah,
      'daily-duas': IslamicGlyph.daily,
      'morning-evening': IslamicGlyph.morningEvening,
      'names99': IslamicGlyph.names99,
      'rules': IslamicGlyph.rules,
      'tasbih': IslamicGlyph.tasbih,
      'qibla': IslamicGlyph.qibla,
      'favourites': IslamicGlyph.favourites,
    };
    for (final e in tiles.entries) {
      expect(
        find.descendant(
          of: find.byKey(ValueKey('ibadat-tile-${e.key}')),
          matching: find.byKey(ValueKey('ibadat-glyph-${e.value.name}')),
        ),
        findsOneWidget,
        reason: e.key,
      );
    }
    expect(t.takeException(), isNull);
  });

  test('the web draws the same path data', () {
    final web = File('../frontend/src/components/ibadat/IslamicIcons.tsx');
    // the app on its own, without the web next to it
    if (!web.existsSync()) return;
    final src = web.readAsStringSync();
    for (final g in IslamicGlyph.values) {
      final block = RegExp(
        '\\n  ${g.name}: \\[(.*?)\\n  \\],',
        dotAll: true,
      ).firstMatch(src);
      expect(block, isNotNull, reason: 'web has no ${g.name}');
      final webPaths = [
        for (final m in RegExp(r'd: "([^"]+)"').allMatches(block!.group(1)!))
          m.group(1)!,
      ];
      expect(webPaths, islamicGlyphPathData(g), reason: g.name);
    }
  });
}

import 'dart:io';

import 'package:flutter/painting.dart' show HSVColor;
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/rendering.dart' show Color;

/// The app palette is navy / blue / sky / aqua + red (overdue, delete) + amber (late, snooze). Green is not part of it.
/// (The only green allowed anywhere is Google's own "G" mark — drawn in code on the sign-in button. That one line
/// carries the marker `google-brand` and is skipped.)
bool _green(int r, int g, int b) {
  final hsv = HSVColor.fromColor(Color.fromARGB(255, r, g, b));
  return hsv.hue >= 70 &&
      hsv.hue <= 170 &&
      hsv.saturation > 0.12 &&
      hsv.value > 0.15;
}

void main() {
  final sources = [
    for (final f in Directory(
      'lib',
    ).listSync(recursive: true).whereType<File>())
      if (f.path.endsWith('.dart')) f,
  ];

  test('lib/ names no green material colours', () {
    final named = RegExp(
      r'\b(AppColors\.green\w*|Colors\.(green|lightGreen|greenAccent|lightGreenAccent|lime|limeAccent|teal|tealAccent)\w*)\b',
    );
    final offenders = <String>[];
    for (final f in sources) {
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (lines[i].trimLeft().startsWith('//')) continue;
        if (named.hasMatch(lines[i])) {
          offenders.add('${f.path}:${i + 1}  ${lines[i].trim()}');
        }
      }
    }
    expect(offenders, isEmpty, reason: offenders.join('\n'));
  });

  test('every hard-coded colour in lib/ is outside the green hues', () {
    final offenders = <String>[];
    final hex = RegExp(
      r'0x[0-9A-Fa-f]{2}([0-9A-Fa-f]{2})([0-9A-Fa-f]{2})([0-9A-Fa-f]{2})\b',
    );
    final argb = RegExp(
      r'Color\.fromARGB\(\s*\d+\s*,\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)\s*\)',
    );
    final rgbo = RegExp(
      r'Color\.fromRGBO\(\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)\s*,',
    );
    for (final f in sources) {
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final l = lines[i];
        if (l.trimLeft().startsWith('//')) continue;
        if (l.contains('google-brand')) continue; // Google's own logo colours
        for (final m in hex.allMatches(l)) {
          final v = [
            for (var k = 1; k <= 3; k++) int.parse(m.group(k)!, radix: 16),
          ];
          if (_green(v[0], v[1], v[2])) {
            offenders.add('${f.path}:${i + 1}  ${m.group(0)}');
          }
        }
        for (final m in [...argb.allMatches(l), ...rgbo.allMatches(l)]) {
          final v = [for (var k = 1; k <= 3; k++) int.parse(m.group(k)!)];
          if (_green(v[0], v[1], v[2])) {
            offenders.add('${f.path}:${i + 1}  ${m.group(0)}');
          }
        }
      }
    }
    expect(offenders, isEmpty, reason: offenders.join('\n'));
  });

  test('no colour is derived from a seed (a seed can turn green)', () {
    final offenders = <String>[];
    for (final f in sources) {
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (lines[i].trimLeft().startsWith('//')) continue;
        if (RegExp(r'fromSeed|HSLColor\.fromAHSL|HSVColor\.fromAHSV')
            .hasMatch(lines[i])) {
          offenders.add('${f.path}:${i + 1}  ${lines[i].trim()}');
        }
      }
    }
    expect(offenders, isEmpty, reason: offenders.join('\n'));
  });

  test('the checker itself catches green and lets the palette through', () {
    expect(_green(0x2E, 0xA0, 0x43), isTrue); // a typical success green
    expect(_green(0x10, 0xB9, 0x81), isTrue); // emerald
    expect(_green(0xA0, 0xE0, 0xEF), isFalse); // AQUA
    expect(_green(0x60, 0xC1, 0xE5), isFalse); // SKY
    expect(_green(0x00, 0x5A, 0x9C), isFalse); // BLUE
    expect(_green(0x1B, 0x36, 0x5D), isFalse); // NAVY
    expect(_green(0xF5, 0x9E, 0x0B), isFalse); // amber
    expect(_green(0xE1, 0x1D, 0x48), isFalse); // rose
  });
}

import 'dart:math' as math;

import 'package:app/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

double _lin(double c) =>
    c <= 0.03928 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
double _lum(Color c) =>
    0.2126 * _lin(c.r) + 0.7152 * _lin(c.g) + 0.0722 * _lin(c.b);
double contrast(Color a, Color b) {
  final l1 = _lum(a), l2 = _lum(b);
  return (math.max(l1, l2) + 0.05) / (math.min(l1, l2) + 0.05);
}

void main() {
  test('brand palette values', () {
    expect(AppColors.navy, const Color(0xFF1B365D));
    expect(AppColors.blue, const Color(0xFF005A9C));
    expect(AppColors.sky, const Color(0xFF60C1E5));
    expect(AppColors.aqua, const Color(0xFFA0E0EF));
  });

  test('light scheme uses the palette', () {
    expect(lightScheme.primary, AppColors.blue);
    expect(lightScheme.primaryContainer, AppColors.aquaSoft);
    expect(lightScheme.surface, const Color(0xFFF4F8FB));
    expect(lightScheme.outlineVariant, const Color(0xFFD5E1EB));
    expect(lightScheme.onSurfaceVariant, const Color(0xFF475C72));
  });

  test('dark scheme uses the palette (sky primary)', () {
    expect(darkScheme.primary, AppColors.sky);
    expect(darkScheme.primaryContainer, AppColors.navy);
    expect(darkScheme.surface, const Color(0xFF0A1426));
    expect(darkScheme.surfaceContainerLow, const Color(0xFF14213A));
    expect(darkScheme.onSurface, const Color(0xFFEAF2F8));
  });

  test('buildTheme exposes the schemes', () {
    expect(buildTheme(Brightness.light).colorScheme.primary, AppColors.blue);
    expect(buildTheme(Brightness.dark).colorScheme.primary, AppColors.sky);
  });

  test('text contrast >= 4.5 on key pairs', () {
    for (final s in [lightScheme, darkScheme]) {
      expect(
        contrast(s.primary, s.onPrimary),
        greaterThanOrEqualTo(4.5),
        reason: '${s.brightness} primary/onPrimary',
      );
      expect(
        contrast(s.onSurface, s.surface),
        greaterThanOrEqualTo(4.5),
        reason: '${s.brightness} onSurface/surface',
      );
      expect(
        contrast(s.onSurfaceVariant, s.surface),
        greaterThanOrEqualTo(4.5),
        reason: '${s.brightness} onSurfaceVariant/surface',
      );
      expect(
        contrast(s.onPrimaryContainer, s.primaryContainer),
        greaterThanOrEqualTo(4.5),
        reason: '${s.brightness} container',
      );
      expect(
        contrast(s.onSurface, s.surfaceContainerLow),
        greaterThanOrEqualTo(4.5),
        reason: '${s.brightness} card',
      );
      expect(
        contrast(s.primary, s.surface),
        greaterThanOrEqualTo(4.5),
        reason: '${s.brightness} primary text on surface',
      );
    }
  });

  test('section accents readable on their background', () {
    expect(
      contrast(AppColors.today(Brightness.light), lightScheme.surface),
      greaterThanOrEqualTo(4.5),
    );
    expect(
      contrast(AppColors.tomorrow(Brightness.light), lightScheme.surface),
      greaterThanOrEqualTo(4.5),
    );
    expect(
      contrast(AppColors.today(Brightness.dark), darkScheme.surface),
      greaterThanOrEqualTo(4.5),
    );
    expect(
      contrast(AppColors.tomorrow(Brightness.dark), darkScheme.surface),
      greaterThanOrEqualTo(4.5),
    );
    expect(
      contrast(AppColors.later(Brightness.light), lightScheme.surface),
      greaterThanOrEqualTo(4.5),
    );
    expect(
      contrast(AppColors.later(Brightness.dark), darkScheme.surface),
      greaterThanOrEqualTo(4.5),
    );
  });

  test('white text on hero gradient start/mid is readable; onAccent picks a readable colour', () {
    expect(contrast(Colors.white, AppColors.navy), greaterThanOrEqualTo(4.5));
    expect(contrast(Colors.white, AppColors.blue), greaterThanOrEqualTo(4.5));
    for (final f in [
      AppColors.sky,
      AppColors.aqua,
      AppColors.skyDeep,
      AppColors.blue,
      AppColors.rose,
    ]) {
      expect(
        contrast(AppColors.onAccent(f), f),
        greaterThanOrEqualTo(4.5),
        reason: '$f',
      );
    }
  });
}

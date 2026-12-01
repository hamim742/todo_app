import 'dart:convert';
import 'dart:io';

import 'package:app/l10n/lang.dart';
import 'package:app/utils/bangla_calendar.dart';
import 'package:app/utils/bangla_format.dart';
import 'package:app/utils/dates.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _fx(String name) =>
    jsonDecode(File('test/fixtures/$name').readAsStringSync())
        as Map<String, dynamic>;

void main() {
  group('বঙ্গাব্দ — shared/bangla-date-fixtures.json', () {
    final fx = _fx('bangla-date-fixtures.json');
    test(
      'month names match the shared list',
      () => expect(banglaCalendarMonths, fx['months']),
    );
    for (final c in fx['cases'] as List) {
      test('${c['date']} → ${c['expect']}', () {
        expect(
          toBanglaDate(DateTime.parse(c['date'] as String)).bangla,
          c['expect'],
        );
      });
    }
  });

  group('Bangla time & day labels — shared/bangla-format-fixtures.json', () {
    final fx = _fx('bangla-format-fixtures.json');
    test('weekday + month names match', () {
      expect(banglaWeekdays, fx['weekdays']);
      expect(banglaMonths, fx['months']);
    });
    for (final c in fx['time'] as List) {
      test('${c['hm']} → ${c['expect']}', () {
        final p = (c['hm'] as String).split(':');
        expect(
          banglaTime(DateTime(2026, 12, 1, int.parse(p[0]), int.parse(p[1]))),
          c['expect'],
        );
      });
    }
    final now = DateTime.parse((fx['dayLabel'] as Map)['now'] as String);
    for (final c in (fx['dayLabel'] as Map)['cases'] as List) {
      test('day ${c['date']} → ${c['expect']}', () {
        expect(
          banglaDayLabel(DateTime.parse(c['date'] as String), now),
          c['expect'],
        );
      });
    }
  });

  group('language switch', () {
    tearDown(() => appLang.value = AppLang.en);
    test('digits + labels follow the UI language', () {
      final d = DateTime(2026, 12, 4, 17, 0);
      final now = DateTime(2026, 12, 1, 10);
      appLang.value = AppLang.en;
      expect(timeLabel(d), '5:00 PM');
      expect(relativeDay(d, now), 'Fri, Dec 4');
      expect(n(25), '25');
      appLang.value = AppLang.bn;
      expect(timeLabel(d), 'বিকাল ৫:০০');
      expect(relativeDay(d, now), 'শুক্রবার, ৪ ডিসেম্বর');
      expect(n(25), '২৫');
      expect(nums('3 of 5'), '৩ of ৫');
    });
  });

  group('হিজরি (approximate)', () {
    test('adjustment shifts the day', () {
      final base = toHijriDate(DateTime(2026, 12, 1));
      final adj = toHijriDate(DateTime(2026, 12, 1), adjustDays: -1);
      expect(base.year, greaterThanOrEqualTo(1448));
      expect(adj.day == base.day - 1 || adj.month != base.month, isTrue);
      expect(base.bangla, contains(' '));
      expect(base.latin, isNot(contains('null')));
    });
  });
}

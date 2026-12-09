import 'package:app/utils/banglish.dart';
import 'package:app/utils/voice_parser.dart';
import 'package:flutter_test/flutter_test.dart';

String? _fmt(DateTime? d) {
  if (d == null) return null;
  String p(int n) => n.toString().padLeft(2, '0');
  return '${d.year}-${p(d.month)}-${p(d.day)}T${p(d.hour)}:${p(d.minute)}';
}

void main() {
  // Tuesday 2026-12-01 10:30, same clock as the shared fixtures
  final now = DateTime(2026, 12, 1, 10, 30);

  final cases = <(String, String, String?, {String? repeat, int? remind})>[
    (
      'kal bikel 5tay mayke phone korbo',
      'Mayke phone korbo',
      '2026-12-02T17:00',
      repeat: null,
      remind: null,
    ),
    (
      'Aj ratt 10 tay bat khaboo',
      'Bat khaboo',
      '2026-12-01T22:00',
      repeat: null,
      remind: null,
    ),
    (
      'porshu sokal 8tay meeting',
      'Meeting',
      '2026-12-03T08:00',
      repeat: null,
      remind: null,
    ),
    (
      'ajke dupur 2 tay ghum',
      'Ghum',
      '2026-12-01T14:00',
      repeat: null,
      remind: null,
    ),
    (
      'proti bochor ammur birthday',
      'Ammur birthday',
      null,
      repeat: 'yearly',
      remind: null,
    ),
    (
      'protidin raat 10tay oshudh khabo',
      'Oshudh khabo',
      '2026-12-01T22:00',
      repeat: 'daily',
      remind: null,
    ),
    (
      'robibar sokal 9tay bazar',
      'Bazar',
      '2026-12-06T09:00',
      repeat: null,
      remind: null,
    ),
    (
      '10 minute age mone koriye dio kal 5tay class',
      'Class',
      '2026-12-02T17:00',
      repeat: null,
      remind: 10,
    ),
    ('sare 5tay chai', 'Chai', '2026-12-01T17:30', repeat: null, remind: null),
    (
      'kal shondhay 7tay bondhu der sathe dekha',
      'Bondhu der sathe dekha',
      '2026-12-02T19:00',
      repeat: null,
      remind: null,
    ),
    // mixed Bangla + Banglish
    (
      'কাল bikel 4tay doctor',
      'Doctor',
      '2026-12-02T16:00',
      repeat: null,
      remind: null,
    ),
  ];
  for (final c in cases) {
    test('Banglish: ${c.$1}', () {
      final r = parseVoiceTask(c.$1, now: now);
      expect(r.title, c.$2);
      expect(_fmt(r.dueAt), c.$3);
      expect(r.repeat, c.repeat);
      expect(r.remindBefore, c.remind);
      expect(r.language, 'bn');
    });
  }

  group('English is left alone', () {
    for (final t in [
      'Share the report with Sara',
      'Rate the app',
      'Feed the rat',
      'Call mom tomorrow at 5 pm',
      'Check the age of the account',
    ]) {
      test(
        t,
        () =>
            expect(normalizeBanglish(t), t.replaceAll('tomorrow', 'tomorrow')),
      );
    }
    test('title keeps its words', () {
      final r = parseVoiceTask(
        'Share the report with Sara tomorrow at 5 pm',
        now: now,
      );
      expect(r.title, 'Share the report with Sara');
      expect(_fmt(r.dueAt), '2026-12-02T17:00');
      expect(r.language, 'en');
    });
  });
}

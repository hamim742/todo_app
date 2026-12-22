// Typos and Banglish day words ("tomorow", "tmrw", "2moro", "kalke", "porshu", "ajke", "tonite") — the same list
// as the website's voiceParser.ts. Kept out of shared/voice-fixtures.json on purpose (Dart-only test).
import 'package:app/utils/smart_fill.dart';
import 'package:app/utils/voice_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 12, 22, 10); // a Tuesday morning
  DateTime day(int offset, int h) =>
      DateTime(now.year, now.month, now.day + offset, h);

  group('tomorrow', () {
    for (final w in [
      'tomorow',
      'tommorow',
      'tommorrow',
      'tmrw',
      'tmrow',
      'tmr',
      '2morrow',
      '2moro',
      '2mrw',
      'kal',
      'kalke',
      'agami kal',
      'Tomorow',
    ]) {
      test('"$w"', () {
        final r = parseVoiceTask('Call mom $w at 5 pm', now: now);
        expect(r.dueAt, day(1, 17), reason: w);
        expect(r.title.toLowerCase(), 'call mom', reason: w);
      });
    }
  });

  group('day after tomorrow', () {
    for (final w in ['porshu', 'porsu', 'porshudin', 'day after tomorow']) {
      test('"$w"', () {
        final r = parseVoiceTask('Pay rent $w at 11 am', now: now);
        expect(r.dueAt, day(2, 11), reason: w);
        expect(r.title.toLowerCase(), 'pay rent', reason: w);
      });
    }
  });

  group('today', () {
    for (final w in ['ajke', 'aaj', 'aajke', 'ajk']) {
      test('"$w"', () {
        final r = parseVoiceTask('Buy milk $w at 6 pm', now: now);
        expect(r.dueAt, day(0, 18), reason: w);
        expect(r.title.toLowerCase(), 'buy milk', reason: w);
      });
    }

    test('"tonite" means tonight', () {
      final r = parseVoiceTask('Call dad tonite', now: now);
      expect(r.dueAt?.day, now.day);
      expect(r.dueAt!.hour, greaterThanOrEqualTo(18));
      expect(r.title.toLowerCase(), 'call dad');
    });
  });

  test('"Tom" is a name, not tomorrow', () {
    final r = parseVoiceTask('Call Tom at 5 pm', now: now);
    expect(r.title, 'Call Tom');
    expect(r.dueAt, day(0, 17));
    final t = parseVoiceTask('Meet Tommy at 5 pm', now: now);
    expect(t.title, 'Meet Tommy');
    expect(t.dueAt, day(0, 17));
  });

  test('typed into the form: "Fill from text" understands the typo too', () {
    final s = smartFillFor('Doctor tmrw 9 am', now: now);
    expect(s, isNotNull);
    expect(s!.parsed.dueAt, day(1, 9));
  });
}

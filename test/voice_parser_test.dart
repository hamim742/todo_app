import 'dart:convert';
import 'dart:io';

import 'package:app/utils/voice_parser.dart';
import 'package:flutter_test/flutter_test.dart';

String? _fmt(DateTime? d) {
  if (d == null) return null;
  String p(int n) => n.toString().padLeft(2, '0');
  return '${d.year}-${p(d.month)}-${p(d.day)}T${p(d.hour)}:${p(d.minute)}';
}

void main() {
  final fx = jsonDecode(
    File('test/fixtures/voice-fixtures.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  final nowParts = (fx['now'] as String)
      .split(RegExp('[-T:]'))
      .map(int.parse)
      .toList();
  final now = DateTime(
    nowParts[0],
    nowParts[1],
    nowParts[2],
    nowParts[3],
    nowParts[4],
  );
  final cases = (fx['cases'] as List).cast<Map<String, dynamic>>();

  group('shared fixtures (identical to the website)', () {
    test('there are 39 cases', () => expect(cases.length, 39));
    for (final c in cases) {
      test(c['text'] as String, () {
        final r = parseVoiceTask(c['text'] as String, now: now);
        final got = <String, Object?>{
          'title': r.title,
          'dueAt': _fmt(r.dueAt),
          'remindBefore': r.remindBefore,
          'repeat': r.repeat,
          'priority': r.priority,
          'language': r.language,
        };
        for (final e in (c['expect'] as Map<String, dynamic>).entries) {
          expect(got[e.key], e.value, reason: '${e.key} for "${c['text']}"');
        }
      });
    }
  });

  group('edge cases', () {
    test('Bangla digits and ASCII digits give the same result', () {
      final a = parseVoiceTask('কাল বিকাল ৫টায় ক্লাস', now: now);
      final b = parseVoiceTask('কাল বিকাল 5টায় ক্লাস', now: now);
      expect(_fmt(a.dueAt), _fmt(b.dueAt));
      expect(a.title, b.title);
      expect(_fmt(a.dueAt), '2026-12-02T17:00');
    });

    test('spelled-out Bangla hour words work', () {
      final r = parseVoiceTask('কাল বিকাল পাঁচটায় ক্লাস', now: now);
      expect(_fmt(r.dueAt), '2026-12-02T17:00');
      expect(r.title, 'ক্লাস');
    });

    test('mixed-language sentence keeps both parts', () {
      final r = parseVoiceTask('Call রহিম কাল বিকাল 5টায়', now: now);
      expect(r.language, 'bn');
      expect(r.title, 'Call রহিম');
      expect(_fmt(r.dueAt), '2026-12-02T17:00');
    });

    test('empty / whitespace input is safe', () {
      for (final input in ['', '   ', '\n']) {
        final r = parseVoiceTask(input, now: now);
        expect(r.title, '');
        expect(r.dueAt, isNull);
        expect(r.hasDetails, isFalse);
        expect(r.language, 'en');
      }
    });

    test('only-filler input keeps the original text as the title', () {
      final r = parseVoiceTask('remind me', now: now);
      expect(r.title, 'Remind me');
      final bn = parseVoiceTask('মনে করিয়ে দাও', now: now);
      expect(bn.title, 'মনে করিয়ে দাও');
    });

    test('a time that already passed today moves to tomorrow without losing the time', () {
      final r = parseVoiceTask('Wake up at 6 am', now: now);
      expect(_fmt(r.dueAt), '2026-12-02T06:00');
    });

    test('a weekday said on that weekday means next week', () {
      final r = parseVoiceTask(
        'Gym on Tuesday at 7 am',
        now: now,
      ); // now is a Tuesday
      expect(_fmt(r.dueAt), '2026-12-08T07:00');
    });

    test('crossing a month end', () {
      final r = parseVoiceTask(
        'Pay rent tomorrow at 9 am',
        now: DateTime(2026, 12, 31, 8, 0),
      );
      expect(_fmt(r.dueAt), '2027-01-01T09:00');
    });

    test(
      'hasDetails is true only when something besides the title was heard',
      () {
        expect(parseVoiceTask('Buy milk', now: now).hasDetails, isFalse);
        expect(parseVoiceTask('Buy milk urgent', now: now).hasDetails, isTrue);
      },
    );
  });
}

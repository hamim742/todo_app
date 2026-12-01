import 'package:app/utils/smart_fill.dart';
import 'package:flutter_test/flutter_test.dart';

final now = DateTime(2026, 12, 1, 10, 30); // a Tuesday

void main() {
  group('smartFillFor', () {
    test('finds a date and time in English', () {
      final s = smartFillFor('Call mom tomorrow at 5 pm', now: now)!;
      expect(s.parsed.title, 'Call mom');
      expect(s.parsed.dueAt, DateTime(2026, 12, 2, 17));
      expect(s.summary, 'Tomorrow · 5:00 PM');
      expect(s.titleEmpty, isFalse);
      expect(s.source, 'Call mom tomorrow at 5 pm');
    });

    test('finds a date and time in Bangla (keyboard dictation)', () {
      final s = smartFillFor('আগামীকাল বিকাল ৫টায় মাকে ফোন করা', now: now)!;
      expect(s.parsed.title, 'মাকে ফোন করা');
      expect(s.parsed.dueAt, DateTime(2026, 12, 2, 17));
      expect(s.summary, 'Tomorrow · 5:00 PM');
    });

    test('summary lists repeat, reminder and priority too', () {
      final s = smartFillFor(
        'Urgent: take medicine every day at 9 pm remind me 30 minutes before',
        now: now,
      )!;
      expect(
        s.summary,
        'Today · 9:00 PM · Repeats daily · Reminder 30 min before · High priority',
      );
    });

    test('plain text with nothing detected shows nothing', () {
      expect(smartFillFor('Buy groceries', now: now), isNull);
      expect(smartFillFor('বাংলা শেখা', now: now), isNull);
      expect(smartFillFor('', now: now), isNull);
      expect(smartFillFor('ab', now: now), isNull);
    });

    test('text that is only a date leaves nothing for the title', () {
      final s = smartFillFor('tomorrow at 5 pm', now: now)!;
      expect(s.titleEmpty, isTrue);
      expect(s.parsed.dueAt, DateTime(2026, 12, 2, 17));
    });

    test('is never applied by itself: it only describes', () {
      final s = smartFillFor('Dentist next week', now: now)!;
      expect(s.parsed.dueAt, DateTime(2026, 12, 8, 9));
      expect(s.summary, 'Tue, Dec 8 · 9:00 AM');
    });
  });

  test('smartFillSummary: reminder wording', () {
    String sum(String t) => smartFillFor(t, now: now)!.summary;
    expect(
      sum('Meeting tomorrow at 4 pm 1 hour before'),
      contains('Reminder 1 hour before'),
    );
    expect(
      sum('Meeting tomorrow at 4 pm 10 minutes before'),
      contains('Reminder 10 min before'),
    );
  });
}
